// ResidentPiano の音源エンジン。
//
// sfizz（SFZ サンプラー）を包み、MIDI 入力スレッド・制御スレッド・オーディオスレッドの
// 3 つから安全に使えるようにする。OS に依存しないので、Linux でもテストできる。
//
// スレッドの約束:
//   [制御] 1 本の直列キューからだけ呼ぶ。
//   [MIDI] CoreMIDI の受信スレッド 1 本からだけ呼ぶ。ロックもメモリ確保もしない。
//   [音声] オーディオの描画コールバックからだけ呼ぶ。ロックもメモリ確保もしない。

#ifndef RP_ENGINE_H
#define RP_ENGINE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct rp_engine rp_engine;

/// [制御] エンジンを作る。この時点では音源を持たず、メモリはほとんど使わない。
rp_engine *rp_engine_create(void);
/// [制御] 音声出力を止めてから呼ぶ。
void rp_engine_destroy(rp_engine *engine);

/// [制御] 出力のサンプルレートを決める。音声出力が止まっている間だけ呼べる。
void rp_engine_set_sample_rate(rp_engine *engine, double sample_rate);

/// [制御] SFZ を読み込む。演奏中に呼んでもよく、鳴っている音は前の楽器のまま消えていく。
/// 失敗すると false を返し、音源なしの状態になる。
///
/// wide_path は、音がない鍵盤を補った SFZ（scripts/widen.py が作る）。中のパスは sfz_path の場所から
/// たどる。補う必要のない楽器では NULL。low から high までの外の鍵盤は、オクターブ単位でずらして鳴らす。
bool rp_engine_load(rp_engine *engine, const char *sfz_path, const char *wide_path, int low, int high, float gain_db);
/// [制御] 音源を捨ててメモリを返す。音声出力が止まっている間だけ呼べる。
void rp_engine_unload(rp_engine *engine);
/// [制御] 音源が読み込まれているか。
bool rp_engine_is_loaded(const rp_engine *engine);
/// [制御] 読み込んだ SFZ が参照していて、見つからなかったファイルの数。
int rp_engine_missing_files(const rp_engine *engine);

/// [制御] 鳴っている音と、まだ描画していない演奏をすべて捨てる。ペダルなどの状態も戻す。
void rp_engine_panic(rp_engine *engine);
/// [制御] 演奏を受け付けるか。false の間に届いたメッセージは捨てる。最初は true。
void rp_engine_set_accepting(rp_engine *engine, bool accepting);

/// [MIDI] MIDI 1.0 のチャンネルメッセージを 1 つ渡す。
/// 音声出力が眠っていて、起こす必要があるときに true を返す。
bool rp_engine_midi(rp_engine *engine, uint8_t status, uint8_t data1, uint8_t data2);

/// [制御] 音声出力を動かす直前に true、止める直前に false を渡す。
/// false を渡したときの戻り値が true なら、止めている間に演奏が届いたので、すぐ起こし直す。
bool rp_engine_set_awake(rp_engine *engine, bool awake);

/// [音声] ステレオで frames フレーム書き込む。
void rp_engine_render(rp_engine *engine, float *left, float *right, int frames);

/// [どこからでも] 無音で、かつ演奏の入力もない状態が続いている秒数。
double rp_engine_silent_seconds(const rp_engine *engine);

#ifdef __cplusplus
}
#endif

#endif
