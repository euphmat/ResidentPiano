// 音源の検査ツール。SFZ を ResidentPiano のエンジンで読み込み、
// 読み込み時間・メモリ・欠けたファイル・鳴らない鍵盤・音量・処理の重さを 1 行の JSON で出す。
// カタログの gainDb は、この結果の loudness_db を基準値にそろえて決める。
//
// 使い方: rp-audit <file.sfz> [低い鍵盤 高い鍵盤] [--wide wide.sfz] [--play 低い端 高い端] [--wav out.wav]
//         rp-audit --export <file.sfz> [wide.sfz]
// 鳴らない鍵盤は 128 鍵すべてで、音量は [低い鍵盤 高い鍵盤] の中で調べる。--wide と --play は、
// rp_engine_load の wide_path と low・high にあたる。--export は、読み込んだ SFZ を 1 つにまとめて出す。

#include "rp_engine.h"

#include <sfizz.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iterator>
#include <string>
#include <thread>
#include <vector>

#if defined(__APPLE__)
#include <mach/mach.h>
#endif

namespace {

using Clock = std::chrono::steady_clock;
constexpr double kRate = 48000.0;
constexpr int kBlock = 128;

double seconds(Clock::duration duration) { return std::chrono::duration<double>(duration).count(); }

double residentMegabytes()
{
#if defined(__APPLE__)
    task_vm_info_data_t info {};
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, reinterpret_cast<task_info_t>(&info), &count) != KERN_SUCCESS)
        return 0.0;
    return static_cast<double>(info.phys_footprint) / 1.0e6;
#else
    long total = 0;
    long resident = 0;
    if (FILE *file = std::fopen("/proc/self/statm", "r")) {
        if (std::fscanf(file, "%ld %ld", &total, &resident) != 2)
            resident = 0;
        std::fclose(file);
    }
    return static_cast<double>(resident) * 4096.0 / 1.0e6;
#endif
}

struct Recorder {
    rp_engine *engine;
    std::vector<float> interleaved;
    double renderSeconds { 0.0 };
    double audioSeconds { 0.0 };
    double worstBlock { 0.0 };
    bool keep { false };

    struct Level {
        double peak { 0.0 };
        double loudness { 0.0 }; // 100 ms ごとの RMS の最大値
    };

    /// 実時間の速さで描画する。ディスクからの読み込みが間に合うかも含めて確かめるため。
    Level run(double duration, double speed)
    {
        Level level;
        float left[kBlock];
        float right[kBlock];
        const int blocks = static_cast<int>(duration * kRate / kBlock);
        const int window = static_cast<int>(0.1 * kRate / kBlock);
        double energy = 0.0;
        int filled = 0;
        const auto start = Clock::now();
        for (int block = 0; block < blocks; ++block) {
            const auto before = Clock::now();
            rp_engine_render(engine, left, right, kBlock);
            const double spent = seconds(Clock::now() - before);
            renderSeconds += spent;
            worstBlock = std::max(worstBlock, spent);
            audioSeconds += kBlock / kRate;
            for (int i = 0; i < kBlock; ++i) {
                level.peak = std::max({ level.peak, std::fabs(static_cast<double>(left[i])), std::fabs(static_cast<double>(right[i])) });
                energy += 0.5 * (static_cast<double>(left[i]) * left[i] + static_cast<double>(right[i]) * right[i]);
                if (keep) {
                    interleaved.push_back(left[i]);
                    interleaved.push_back(right[i]);
                }
            }
            if (++filled == window) {
                level.loudness = std::max(level.loudness, std::sqrt(energy / (window * kBlock)));
                energy = 0.0;
                filled = 0;
            }
            if (speed > 0.0) {
                const auto due = start + std::chrono::duration_cast<Clock::duration>(std::chrono::duration<double>((block + 1) * kBlock / kRate / speed));
                std::this_thread::sleep_until(due);
            }
        }
        return level;
    }
};

/// #include と #define を展開した SFZ を出す。
int exportInstrument(const char *path, const char *widePath)
{
    sfizz_synth_t *synth = sfizz_create_synth();
    std::string text;
    if (widePath != nullptr) {
        std::ifstream file(widePath, std::ios::binary);
        text.assign(std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>());
    }
    const bool loaded = (widePath != nullptr ? sfizz_load_string(synth, path, text.c_str()) : sfizz_load_file(synth, path))
        && sfizz_get_num_missing_files(synth) == 0;
    if (loaded) {
        char *exported = sfizz_export_string(synth, path, SFIZZ_EXPORT_GROUPS_ONLY);
        std::fputs(exported, stdout);
        sfizz_free_memory(exported);
    }
    sfizz_free(synth);
    return loaded ? 0 : 1;
}

double decibels(double value) { return 20.0 * std::log10(std::max(value, 1.0e-7)); }

void writeWave(const std::string &path, const std::vector<float> &samples)
{
    FILE *file = std::fopen(path.c_str(), "wb");
    if (file == nullptr)
        return;
    const uint32_t dataBytes = static_cast<uint32_t>(samples.size() * sizeof(float));
    const uint32_t riffBytes = 36 + dataBytes;
    const uint32_t formatBytes = 16;
    const uint16_t format = 3;
    const uint16_t channels = 2;
    const uint32_t rate = static_cast<uint32_t>(kRate);
    const uint32_t byteRate = rate * 8;
    const uint16_t frameBytes = 8;
    const uint16_t bits = 32;
    std::fwrite("RIFF", 1, 4, file);
    std::fwrite(&riffBytes, 4, 1, file);
    std::fwrite("WAVEfmt ", 1, 8, file);
    std::fwrite(&formatBytes, 4, 1, file);
    std::fwrite(&format, 2, 1, file);
    std::fwrite(&channels, 2, 1, file);
    std::fwrite(&rate, 4, 1, file);
    std::fwrite(&byteRate, 4, 1, file);
    std::fwrite(&frameBytes, 2, 1, file);
    std::fwrite(&bits, 2, 1, file);
    std::fwrite("data", 1, 4, file);
    std::fwrite(&dataBytes, 4, 1, file);
    std::fwrite(samples.data(), sizeof(float), samples.size(), file);
    std::fclose(file);
}

} // namespace

int main(int argc, char **argv)
{
    if (argc >= 3 && std::strcmp(argv[1], "--export") == 0)
        return exportInstrument(argv[2], argc > 3 ? argv[3] : nullptr);

    std::string sfz;
    std::string wide;
    std::string wave;
    int playLow = 0;
    int playHigh = 127;
    std::vector<int> range;
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "--wav") == 0 && i + 1 < argc)
            wave = argv[++i];
        else if (std::strcmp(argv[i], "--wide") == 0 && i + 1 < argc)
            wide = argv[++i];
        else if (std::strcmp(argv[i], "--play") == 0 && i + 2 < argc) {
            playLow = std::atoi(argv[++i]);
            playHigh = std::atoi(argv[++i]);
        }
        else if (sfz.empty())
            sfz = argv[i];
        else
            range.push_back(std::atoi(argv[i]));
    }
    if (sfz.empty()) {
        std::fprintf(stderr, "usage: rp-audit <file.sfz> [low high] [--wide wide.sfz] [--play low high] [--wav out.wav]\n"
                             "       rp-audit --export <file.sfz> [wide.sfz]\n");
        return 2;
    }
    const int low = range.size() > 0 ? range[0] : 36;
    const int high = range.size() > 1 ? range[1] : 96;

    rp_engine *engine = rp_engine_create();
    rp_engine_set_sample_rate(engine, kRate);
    const double before = residentMegabytes();
    const auto start = Clock::now();
    const bool loaded = rp_engine_load(engine, sfz.c_str(), wide.empty() ? nullptr : wide.c_str(), playLow, playHigh, 0.0f);
    const double loadSeconds = seconds(Clock::now() - start);
    const double after = residentMegabytes();
    if (!loaded) {
        std::printf("{\"sfz\":\"%s\",\"loaded\":false}\n", sfz.c_str());
        return 1;
    }

    rp_engine_set_awake(engine, true);
    Recorder recorder { engine, {}, 0.0, 0.0, 0.0, false };

    // 全鍵盤を速く弾いて、鳴らない鍵盤を探す。
    std::string silent;
    std::string levels;
    for (int key = 0; key < 128; ++key) {
        rp_engine_midi(engine, 0x90, static_cast<uint8_t>(key), 90);
        const auto level = recorder.run(0.5, 8.0);
        rp_engine_midi(engine, 0x80, static_cast<uint8_t>(key), 0);
        rp_engine_panic(engine);
        recorder.run(0.02, 6.0);
        if (decibels(level.peak) < -60.0)
            silent += (silent.empty() ? "" : ",") + std::to_string(key);
        levels += (levels.empty() ? "" : ",") + std::to_string(static_cast<int>(std::lround(decibels(level.loudness))));
    }

    // 中央付近の和音を 3 段階の強さで弾いて、音量をそろえる基準を取る。
    recorder.keep = !wave.empty();
    const int root = std::clamp(60, low, std::max(low, high - 12));
    double loudness[3] = {};
    double peak = 0.0;
    const int velocities[3] = { 45, 80, 115 };
    for (int step = 0; step < 3; ++step) {
        for (const int interval : { 0, 4, 7 })
            rp_engine_midi(engine, 0x90, static_cast<uint8_t>(root + interval), static_cast<uint8_t>(velocities[step]));
        const auto level = recorder.run(1.2, 2.0);
        for (const int interval : { 0, 4, 7 })
            rp_engine_midi(engine, 0x80, static_cast<uint8_t>(root + interval), 0);
        recorder.run(0.4, 2.0);
        loudness[step] = decibels(level.loudness);
        peak = std::max(peak, level.peak);
    }

    // ペダルを踏んだまま速く弾き続け、重さとメモリの山を見る。
    recorder.renderSeconds = recorder.audioSeconds = recorder.worstBlock = 0.0;
    rp_engine_midi(engine, 0xB0, 64, 127);
    double busyMemory = 0.0;
    for (int note = 0; note < 60; ++note) {
        const int key = low + (note * 7) % std::max(1, high - low + 1);
        rp_engine_midi(engine, 0x90, static_cast<uint8_t>(key), static_cast<uint8_t>(60 + note % 60));
        recorder.run(0.05, 1.0);
        rp_engine_midi(engine, 0x80, static_cast<uint8_t>(key), 0);
        busyMemory = std::max(busyMemory, residentMegabytes());
    }
    rp_engine_midi(engine, 0xB0, 64, 0);
    recorder.run(0.5, 1.0);

    std::printf("{\"sfz\":\"%s\",\"loaded\":true,\"missing\":%d,\"load_s\":%.2f,\"base_mb\":%.0f,\"loaded_mb\":%.0f,\"busy_mb\":%.0f,"
                "\"silent_keys\":[%s],\"key_db\":[%s],\"loudness_db\":[%.1f,%.1f,%.1f],\"peak_db\":%.1f,\"cpu_percent\":%.1f,\"worst_block_ms\":%.2f}\n",
        sfz.c_str(), rp_engine_missing_files(engine), loadSeconds, before, after, busyMemory, silent.c_str(), levels.c_str(),
        loudness[0], loudness[1], loudness[2], decibels(peak),
        100.0 * recorder.renderSeconds / recorder.audioSeconds, 1000.0 * recorder.worstBlock);

    if (!wave.empty())
        writeWave(wave, recorder.interleaved);
    rp_engine_set_awake(engine, false);
    rp_engine_destroy(engine);
    return 0;
}
