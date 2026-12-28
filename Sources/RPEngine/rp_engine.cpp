#include "rp_engine.h"

#include <sfizz.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstddef>
#include <fstream>
#include <iterator>
#include <memory>
#include <string>
#include <vector>

namespace {

// 1 回に sfizz へ渡すフレーム数の上限。小さいほど内部バッファのメモリが減る。
constexpr int kBlockFrames = 256;
constexpr int kVoices = 128;
// サンプルの先頭だけをメモリに置き、続きはディスクから流す。float の個数。
constexpr unsigned kPreloadFrames = 8192;
// 3 は sinc 補間。既定値の 2（多項式補間）より折り返し雑音が少ない。
constexpr int kLiveSampleQuality = 3;

constexpr float kSilencePeak = 1.0e-5f; // -100 dBFS
constexpr float kLimiterCeiling = 0.97f;

struct MidiEvent {
    uint8_t status;
    uint8_t data1;
    uint8_t data2;
};

/// 楽器が音を出せる鍵盤の範囲。
struct KeyRange {
    uint8_t low { 0 };
    uint8_t high { 127 };

    /// 範囲の外の鍵盤を、オクターブ単位でずらして範囲に収める。音名は変わらない。
    int fold(int key) const noexcept
    {
        if (key < low)
            key += (low - key + 11) / 12 * 12;
        else if (key > high)
            key -= (key - high + 11) / 12 * 12;
        return std::clamp(key, 0, 127);
    }
};

/// 書き手 1・読み手 1 のロックフリーキュー。
class MidiQueue {
public:
    bool push(MidiEvent event) noexcept
    {
        const size_t head = head_.load(std::memory_order_relaxed);
        const size_t next = (head + 1) % kCapacity;
        if (next == tail_.load(std::memory_order_acquire))
            return false;
        slots_[head] = event;
        head_.store(next, std::memory_order_seq_cst);
        return true;
    }

    bool pop(MidiEvent &event) noexcept
    {
        const size_t tail = tail_.load(std::memory_order_relaxed);
        if (tail == head_.load(std::memory_order_acquire))
            return false;
        event = slots_[tail];
        tail_.store((tail + 1) % kCapacity, std::memory_order_release);
        return true;
    }

    bool empty() const noexcept
    {
        return tail_.load(std::memory_order_acquire) == head_.load(std::memory_order_seq_cst);
    }

private:
    static constexpr size_t kCapacity = 1024;
    std::array<MidiEvent, kCapacity> slots_ {};
    std::atomic<size_t> head_ { 0 };
    std::atomic<size_t> tail_ { 0 };
};

struct SynthDeleter {
    void operator()(sfizz_synth_t *synth) const noexcept { sfizz_free(synth); }
};
using SynthPtr = std::unique_ptr<sfizz_synth_t, SynthDeleter>;

// 楽器を替えても引き継ぐコントローラー。ペダルを踏んだまま切り替えられるようにする。
constexpr std::array<uint8_t, 5> kCarriedControllers { 1, 11, 64, 66, 67 };

bool isPedal(uint8_t controller) noexcept
{
    return controller == 64 || controller == 66 || controller == 67;
}

} // namespace

struct rp_engine {
    MidiQueue queue;
    std::atomic<bool> awake { false };
    std::atomic<bool> loaded { false };
    std::atomic<bool> panic { false };
    std::atomic<bool> accepting { true };
    std::atomic<uint32_t> generation { 0 };
    std::atomic<float> instrumentGain { 1.0f };
    std::atomic<KeyRange> keyRange { KeyRange {} };
    std::atomic<uint64_t> silentFrames { 0 };
    std::atomic<double> sampleRate { 48000.0 };

    // 眠っている間に届いた、起こすほどではないメッセージの最後の値（-1 は変化なし）。
    std::array<std::atomic<int>, 128> pendingController {};
    std::atomic<int> pendingPitchWheel { -1 };
    std::atomic<int> pendingPressure { -1 };
    std::atomic<bool> hasPending { false };

    // 制御スレッドが作って捨てる。音声スレッドは描画の間だけ使う。
    SynthPtr synth;
    int missingFiles { 0 };

    // ここから下は音声スレッドだけが触る。
    uint32_t seenGeneration { 0 };
    std::array<int, 128> controller {};
    // 押されている鍵盤ごとの、実際に鳴らした鍵盤（-1 は押されていない）。
    std::array<int, 128> sounding {};
    float currentGain { 0.0f };
    float limiterEnvelope { 0.0f };

    rp_engine()
    {
        for (auto &value : pendingController)
            value.store(-1, std::memory_order_relaxed);
        controller.fill(-1);
        sounding.fill(-1);
    }

    int soundingKey(int key) const noexcept
    {
        const int held = sounding[static_cast<size_t>(key)];
        return held >= 0 ? held : keyRange.load(std::memory_order_relaxed).fold(key);
    }

    void noteOn(sfizz_synth_t *target, int key, int velocity) noexcept
    {
        const int sounded = keyRange.load(std::memory_order_relaxed).fold(key);
        sounding[static_cast<size_t>(key)] = sounded;
        sfizz_send_note_on(target, 0, sounded, velocity);
    }

    /// 押した後に楽器が替わっていても、押したときに鳴らした鍵盤を離す。
    void noteOff(sfizz_synth_t *target, int key, int velocity) noexcept
    {
        const int sounded = soundingKey(key);
        sounding[static_cast<size_t>(key)] = -1;
        // 折り返しで同じ音になる別の鍵盤がまだ押されていれば、鳴らし続ける。
        if (std::find(sounding.begin(), sounding.end(), sounded) == sounding.end())
            sfizz_send_note_off(target, 0, sounded, velocity);
    }

    void dispatch(sfizz_synth_t *target, const MidiEvent &event) noexcept
    {
        const int d1 = event.data1 & 0x7F;
        const int d2 = event.data2 & 0x7F;
        switch (event.status & 0xF0) {
        case 0x80:
            noteOff(target, d1, d2);
            break;
        case 0x90:
            if (d2 == 0)
                noteOff(target, d1, 0);
            else
                noteOn(target, d1, d2);
            break;
        case 0xA0:
            sfizz_send_poly_aftertouch(target, 0, soundingKey(d1), d2);
            break;
        case 0xB0:
            controller[static_cast<size_t>(d1)] = d2;
            if (d1 == 120 || d1 == 123) // 全部の音を止める合図。離した知らせは、もう来ないことがある。
                sounding.fill(-1);
            sfizz_send_cc(target, 0, d1, d2);
            break;
        case 0xD0:
            sfizz_send_channel_aftertouch(target, 0, d1);
            break;
        case 0xE0:
            sfizz_send_pitch_wheel(target, 0, ((d2 << 7) | d1) - 8192);
            break;
        default:
            break;
        }
    }

    void flushPending(sfizz_synth_t *target) noexcept
    {
        if (!hasPending.exchange(false, std::memory_order_acq_rel))
            return;
        for (size_t number = 0; number < pendingController.size(); ++number) {
            const int value = pendingController[number].exchange(-1, std::memory_order_acq_rel);
            if (value >= 0)
                dispatch(target, { 0xB0, static_cast<uint8_t>(number), static_cast<uint8_t>(value) });
        }
        const int wheel = pendingPitchWheel.exchange(-1, std::memory_order_acq_rel);
        if (wheel >= 0)
            dispatch(target, { 0xE0, static_cast<uint8_t>(wheel & 0x7F), static_cast<uint8_t>(wheel >> 7) });
        const int pressure = pendingPressure.exchange(-1, std::memory_order_acq_rel);
        if (pressure >= 0)
            dispatch(target, { 0xD0, static_cast<uint8_t>(pressure), 0 });
    }

    void restoreControllers(sfizz_synth_t *target) noexcept
    {
        for (const uint8_t number : kCarriedControllers) {
            const int value = controller[number];
            if (value >= 0)
                sfizz_send_cc(target, 0, number, value);
        }
    }

    /// 音声出力が止まっている間に、制御スレッドで 1 ブロックだけ空回しする。
    /// sfizz は描画の中でしか、前の楽器の解放や音の停止を行わないため。
    void renderOffline()
    {
        std::vector<float> scratch(static_cast<size_t>(kBlockFrames) * 2);
        render(scratch.data(), scratch.data() + kBlockFrames, kBlockFrames);
    }

    /// 音量を滑らかに変えながら掛け、割れそうなときだけリミッターで抑える。
    float applyOutputStage(float *left, float *right, int frames) noexcept
    {
        const float target = instrumentGain.load(std::memory_order_relaxed);
        const float rate = static_cast<float>(sampleRate.load(std::memory_order_relaxed));
        const float smoothing = 1.0f - std::exp(-1.0f / (0.01f * rate));
        const float release = std::exp(-1.0f / (0.15f * rate));
        float peak = 0.0f;
        for (int i = 0; i < frames; ++i) {
            currentGain += (target - currentGain) * smoothing;
            float l = left[i] * currentGain;
            float r = right[i] * currentGain;
            const float level = std::max(std::fabs(l), std::fabs(r));
            limiterEnvelope = std::max(level, limiterEnvelope * release);
            if (limiterEnvelope > kLimiterCeiling) {
                const float reduction = kLimiterCeiling / limiterEnvelope;
                l *= reduction;
                r *= reduction;
            }
            left[i] = l;
            right[i] = r;
            peak = std::max(peak, level);
        }
        return peak;
    }

    void render(float *left, float *right, int frames) noexcept
    {
        // loaded を先に見る。true なら、synth はもう書き換わらない。
        if (!loaded.load(std::memory_order_acquire)) {
            MidiEvent discarded;
            while (queue.pop(discarded)) { }
            panic.store(false, std::memory_order_relaxed);
            controller.fill(-1);
            sounding.fill(-1);
            std::fill_n(left, frames, 0.0f);
            std::fill_n(right, frames, 0.0f);
            silentFrames.fetch_add(static_cast<uint64_t>(frames), std::memory_order_relaxed);
            return;
        }
        sfizz_synth_t *target = synth.get();

        if (panic.exchange(false, std::memory_order_acq_rel)) {
            MidiEvent discarded;
            while (queue.pop(discarded)) { }
            hasPending.store(false, std::memory_order_relaxed);
            controller.fill(-1);
            sounding.fill(-1);
            sfizz_all_sound_off(target);
            sfizz_send_cc(target, 0, 64, 0);
            sfizz_send_pitch_wheel(target, 0, 0);
        }

        const uint32_t currentGeneration = generation.load(std::memory_order_acquire);
        if (currentGeneration != seenGeneration) {
            seenGeneration = currentGeneration;
            restoreControllers(target);
        }

        flushPending(target);
        bool played = false;
        MidiEvent event;
        while (queue.pop(event)) {
            dispatch(target, event);
            played = true;
        }

        float peak = 0.0f;
        for (int done = 0; done < frames;) {
            const int count = std::min(kBlockFrames, frames - done);
            float *channels[2] = { left + done, right + done };
            sfizz_render_block(target, channels, 2, count);
            peak = std::max(peak, applyOutputStage(channels[0], channels[1], count));
            done += count;
        }

        if (played || peak > kSilencePeak)
            silentFrames.store(0, std::memory_order_relaxed);
        else
            silentFrames.fetch_add(static_cast<uint64_t>(frames), std::memory_order_relaxed);
    }
};

rp_engine *rp_engine_create(void) { return new rp_engine; }

void rp_engine_destroy(rp_engine *engine) { delete engine; }

void rp_engine_set_sample_rate(rp_engine *engine, double sample_rate)
{
    if (engine->sampleRate.load() == sample_rate)
        return;
    engine->sampleRate.store(sample_rate);
    if (engine->synth)
        sfizz_set_sample_rate(engine->synth.get(), static_cast<float>(sample_rate));
}

namespace {

bool loadInstrument(sfizz_synth_t *synth, const char *path, const char *wide_path)
{
    if (wide_path == nullptr)
        return sfizz_load_file(synth, path);
    std::ifstream file(wide_path, std::ios::binary);
    const std::string text { std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>() };
    return !text.empty() && sfizz_load_string(synth, path, text.c_str());
}

} // namespace

bool rp_engine_load(rp_engine *engine, const char *sfz_path, const char *wide_path, int low, int high, float gain_db)
{
    // 音源がない状態からの読み込みでは、できあがるまで音声スレッドに見せない。
    // loaded が false の間、音声スレッドは synth の中身に触れない。
    if (!engine->synth) {
        SynthPtr created { sfizz_create_synth() };
        sfizz_set_samples_per_block(created.get(), kBlockFrames);
        sfizz_set_sample_rate(created.get(), static_cast<float>(engine->sampleRate.load()));
        sfizz_set_num_voices(created.get(), kVoices);
        sfizz_set_preload_size(created.get(), kPreloadFrames);
        sfizz_set_sample_quality(created.get(), SFIZZ_PROCESS_LIVE, kLiveSampleQuality);
        sfizz_set_volume(created.get(), 0.0f);
        engine->synth = std::move(created);
    }

    if (!loadInstrument(engine->synth.get(), sfz_path, wide_path) || sfizz_get_num_regions(engine->synth.get()) == 0) {
        engine->loaded.store(false, std::memory_order_release);
        return false;
    }

    engine->missingFiles = static_cast<int>(sfizz_get_num_missing_files(engine->synth.get()));
    engine->keyRange.store({ static_cast<uint8_t>(low), static_cast<uint8_t>(high) }, std::memory_order_relaxed);
    engine->instrumentGain.store(std::pow(10.0f, gain_db / 20.0f), std::memory_order_relaxed);
    engine->generation.fetch_add(1, std::memory_order_release);
    engine->loaded.store(true, std::memory_order_release);

    if (!engine->awake.load())
        engine->renderOffline();
    return true;
}

void rp_engine_unload(rp_engine *engine)
{
    engine->loaded.store(false, std::memory_order_release);
    engine->synth.reset();
    engine->missingFiles = 0;
}

bool rp_engine_is_loaded(const rp_engine *engine) { return engine->loaded.load(std::memory_order_acquire); }

int rp_engine_missing_files(const rp_engine *engine) { return engine->missingFiles; }

void rp_engine_panic(rp_engine *engine)
{
    engine->panic.store(true, std::memory_order_release);
    if (!engine->awake.load())
        engine->renderOffline();
}

void rp_engine_set_accepting(rp_engine *engine, bool accepting)
{
    engine->accepting.store(accepting, std::memory_order_release);
}

bool rp_engine_midi(rp_engine *engine, uint8_t status, uint8_t data1, uint8_t data2)
{
    const uint8_t kind = status & 0xF0;
    if (kind < 0x80 || kind == 0xC0 || kind == 0xF0 || !engine->accepting.load(std::memory_order_acquire)
        || !engine->loaded.load(std::memory_order_acquire))
        return false;

    const bool sleeping = !engine->awake.load(std::memory_order_seq_cst);
    const bool wakes = kind == 0x80 || kind == 0x90 || (kind == 0xB0 && isPedal(data1 & 0x7F));
    if (sleeping && !wakes) {
        // つまみやホイールだけでは音声出力を起こさない。最後の値だけ覚えておく。
        if (kind == 0xB0)
            engine->pendingController[data1 & 0x7F].store(data2 & 0x7F, std::memory_order_release);
        else if (kind == 0xE0)
            engine->pendingPitchWheel.store(((data2 & 0x7F) << 7) | (data1 & 0x7F), std::memory_order_release);
        else if (kind == 0xD0)
            engine->pendingPressure.store(data1 & 0x7F, std::memory_order_release);
        engine->hasPending.store(true, std::memory_order_release);
        return false;
    }

    engine->queue.push({ status, data1, data2 });
    return !engine->awake.load(std::memory_order_seq_cst);
}

bool rp_engine_set_awake(rp_engine *engine, bool awake)
{
    if (awake && !engine->awake.load()) // 最初の音の立ち上がりが、音量の変化で鈍らないようにする。
        engine->currentGain = engine->instrumentGain.load();
    engine->awake.store(awake, std::memory_order_seq_cst);
    if (awake) {
        engine->silentFrames.store(0, std::memory_order_relaxed);
        return false;
    }
    return !engine->queue.empty();
}

void rp_engine_render(rp_engine *engine, float *left, float *right, int frames)
{
    engine->render(left, right, frames);
}

double rp_engine_silent_seconds(const rp_engine *engine)
{
    return static_cast<double>(engine->silentFrames.load(std::memory_order_relaxed)) / engine->sampleRate.load();
}
