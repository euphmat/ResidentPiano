// 既定の出力デバイスへ、エンジンの音を低遅延で流す（macOS 専用）。
//
// 動いている間だけ coreaudiod が起きる。止めればオーディオ関連の電力はかからない。
// すべての関数は rp_engine の [制御] と同じ直列キューから呼ぶ。

#ifndef RP_AUDIO_H
#define RP_AUDIO_H

#include "rp_engine.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct rp_audio rp_audio;

/// 出力を作る。まだ動かさない。出力デバイスがないときは NULL を返す。
rp_audio *rp_audio_create(rp_engine *engine);
void rp_audio_destroy(rp_audio *audio);

/// 今の既定デバイスのサンプルレートに合わせて動かす。
bool rp_audio_start(rp_audio *audio, uint32_t buffer_frames);
/// 描画コールバックが終わるのを待って止める。
void rp_audio_stop(rp_audio *audio);

/// 動かした後に、既定のデバイスかそのサンプルレートが変わったか。true なら止めて動かし直す。
bool rp_audio_needs_restart(rp_audio *audio);

/// 既定の出力デバイスか、そのサンプルレートが変わったときに呼ばれる。任意のスレッドから届く。
void rp_audio_set_change_handler(rp_audio *audio, void (*handler)(void *context), void *context);

#ifdef __cplusplus
}
#endif

#endif
