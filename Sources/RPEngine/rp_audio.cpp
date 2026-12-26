#if defined(__APPLE__)

#include "rp_audio.h"

#include <AudioToolbox/AudioToolbox.h>
#include <CoreAudio/CoreAudio.h>

#include <algorithm>

struct rp_audio {
    rp_engine *engine { nullptr };
    AudioUnit unit { nullptr };
    bool initialized { false };
    bool running { false };
    AudioDeviceID device { kAudioObjectUnknown };
    double deviceRate { 0.0 };
    void (*changeHandler)(void *) { nullptr };
    void *changeContext { nullptr };
};

namespace {

constexpr AudioUnitElement kOutputBus = 0;

OSStatus renderCallback(void *context, AudioUnitRenderActionFlags *, const AudioTimeStamp *, UInt32, UInt32 frames, AudioBufferList *buffers)
{
    auto *audio = static_cast<rp_audio *>(context);
    auto *left = static_cast<float *>(buffers->mBuffers[0].mData);
    auto *right = static_cast<float *>(buffers->mBuffers[1].mData);
    rp_engine_render(audio->engine, left, right, static_cast<int>(frames));
    return noErr;
}

void unitPropertyChanged(void *context, AudioUnit, AudioUnitPropertyID, AudioUnitScope scope, AudioUnitElement)
{
    auto *audio = static_cast<rp_audio *>(context);
    // 入力側の形式は自分で設定しているので、デバイス側の変化だけを伝える。
    if (scope != kAudioUnitScope_Input && audio->changeHandler != nullptr)
        audio->changeHandler(audio->changeContext);
}

AudioStreamBasicDescription stereoFloat(double sampleRate)
{
    AudioStreamBasicDescription format {};
    format.mSampleRate = sampleRate;
    format.mFormatID = kAudioFormatLinearPCM;
    format.mFormatFlags = kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved;
    format.mBytesPerPacket = sizeof(float);
    format.mFramesPerPacket = 1;
    format.mBytesPerFrame = sizeof(float);
    format.mChannelsPerFrame = 2;
    format.mBitsPerChannel = 32;
    return format;
}

AudioDeviceID currentDevice(rp_audio *audio)
{
    AudioDeviceID device = kAudioObjectUnknown;
    UInt32 size = sizeof(device);
    AudioUnitGetProperty(audio->unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, kOutputBus, &device, &size);
    return device;
}

/// デバイス側のサンプルレート。取れなければ 0。
double currentDeviceRate(rp_audio *audio)
{
    AudioStreamBasicDescription format {};
    UInt32 size = sizeof(format);
    if (AudioUnitGetProperty(audio->unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, kOutputBus, &format, &size) != noErr)
        return 0.0;
    return format.mSampleRate;
}

void uninitialize(rp_audio *audio)
{
    if (audio->initialized)
        AudioUnitUninitialize(audio->unit);
    audio->initialized = false;
}

} // namespace

rp_audio *rp_audio_create(rp_engine *engine)
{
    AudioComponentDescription description {};
    description.componentType = kAudioUnitType_Output;
    description.componentSubType = kAudioUnitSubType_DefaultOutput;
    description.componentManufacturer = kAudioUnitManufacturer_Apple;
    AudioComponent component = AudioComponentFindNext(nullptr, &description);
    if (component == nullptr)
        return nullptr;

    auto *audio = new rp_audio;
    audio->engine = engine;
    if (AudioComponentInstanceNew(component, &audio->unit) != noErr) {
        delete audio;
        return nullptr;
    }

    AURenderCallbackStruct callback { renderCallback, audio };
    AudioUnitSetProperty(audio->unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, kOutputBus, &callback, sizeof(callback));
    AudioUnitAddPropertyListener(audio->unit, kAudioOutputUnitProperty_CurrentDevice, unitPropertyChanged, audio);
    AudioUnitAddPropertyListener(audio->unit, kAudioUnitProperty_StreamFormat, unitPropertyChanged, audio);
    return audio;
}

void rp_audio_destroy(rp_audio *audio)
{
    if (audio == nullptr)
        return;
    rp_audio_stop(audio);
    AudioUnitRemovePropertyListenerWithUserData(audio->unit, kAudioOutputUnitProperty_CurrentDevice, unitPropertyChanged, audio);
    AudioUnitRemovePropertyListenerWithUserData(audio->unit, kAudioUnitProperty_StreamFormat, unitPropertyChanged, audio);
    uninitialize(audio);
    AudioComponentInstanceDispose(audio->unit);
    delete audio;
}

bool rp_audio_start(rp_audio *audio, uint32_t buffer_frames)
{
    if (audio->running)
        return true;

    // デバイスの実際のレートに合わせ、余計なサンプルレート変換を挟まない。
    audio->device = currentDevice(audio);
    audio->deviceRate = currentDeviceRate(audio);
    if (audio->deviceRate <= 0.0)
        return false;
    const double rate = std::clamp(audio->deviceRate, 8000.0, 192000.0);

    uninitialize(audio);
    const AudioStreamBasicDescription format = stereoFloat(rate);
    if (AudioUnitSetProperty(audio->unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, kOutputBus, &format, sizeof(format)) != noErr)
        return false;
    // デバイスが受け付けない大きさなら、デバイスの既定値のまま鳴らす。
    const UInt32 frames = buffer_frames;
    AudioUnitSetProperty(audio->unit, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &frames, sizeof(frames));

    rp_engine_set_sample_rate(audio->engine, rate);
    if (AudioUnitInitialize(audio->unit) != noErr)
        return false;
    audio->initialized = true;

    // 最初の打鍵の準備（ボイスの割り当てと、しばらく触れていないメモリの読み戻し）は時間がかかることがある。
    // 締め切りのある音声スレッドに持ち込まないよう、動かす前に 1 フレームだけ描画して済ませる。
    float left = 0.0f, right = 0.0f;
    rp_engine_render(audio->engine, &left, &right, 1);

    audio->running = AudioOutputUnitStart(audio->unit) == noErr;
    return audio->running;
}

void rp_audio_stop(rp_audio *audio)
{
    if (!audio->running)
        return;
    AudioOutputUnitStop(audio->unit);
    audio->running = false;
}

bool rp_audio_needs_restart(rp_audio *audio)
{
    return audio->running && (currentDevice(audio) != audio->device || currentDeviceRate(audio) != audio->deviceRate);
}

void rp_audio_set_change_handler(rp_audio *audio, void (*handler)(void *), void *context)
{
    audio->changeHandler = handler;
    audio->changeContext = context;
}

#endif
