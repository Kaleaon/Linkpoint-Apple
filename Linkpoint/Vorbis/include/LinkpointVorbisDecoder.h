#ifndef LINKPOINT_VORBIS_DECODER_H
#define LINKPOINT_VORBIS_DECODER_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Status codes returned by lp_vorbis_decode_mono_44100. */
typedef enum lp_vorbis_status {
    LP_VORBIS_OK = 0,
    LP_VORBIS_ERR_INVALID_ARG = -1,
    LP_VORBIS_ERR_NOT_OGG = -2,
    LP_VORBIS_ERR_NOT_VORBIS = -3,
    LP_VORBIS_ERR_BAD_HEADER = -4,
    LP_VORBIS_ERR_UNSUPPORTED = -5,
    LP_VORBIS_ERR_CORRUPT_STREAM = -6,
    LP_VORBIS_ERR_OUT_OF_MEMORY = -7,
    LP_VORBIS_ERR_EMPTY = -8
} lp_vorbis_status_t;

/* Result of decoding an Ogg Vorbis stream into 44.1 kHz mono Float PCM. */
typedef struct lp_vorbis_decode_result {
    float *samples;            /* Heap-allocated mono Float PCM in [-1, 1]; free with lp_vorbis_free */
    size_t sample_count;       /* Number of output mono samples at target_sample_rate_hz */
    int32_t target_sample_rate_hz;
    int32_t source_sample_rate_hz;
    int32_t source_channels;
    int32_t was_truncated;     /* Non-zero if capped at max_output_samples */
    lp_vorbis_status_t status;
} lp_vorbis_decode_result_t;

/* Default Linkpoint target sample rate and 35-second mono cap. */
#define LP_VORBIS_TARGET_SAMPLE_RATE 44100
#define LP_VORBIS_MAX_MONO_SAMPLES (44100u * 35u)

/* Returns 1 if data begins with an OggS page containing a Vorbis identification header. */
int32_t lp_vorbis_probe(const uint8_t *data, size_t size);

/*
 * Decodes an Ogg Vorbis byte buffer into mono Float PCM resampled to
 * target_sample_rate_hz (defaults to 44100 if <= 0) and capped at
 * max_output_samples (defaults to LP_VORBIS_MAX_MONO_SAMPLES if 0).
 * Non-finite samples are sanitized to 0 and clamped to [-1, 1].
 */
lp_vorbis_decode_result_t lp_vorbis_decode_mono(
    const uint8_t *data,
    size_t size,
    int32_t target_sample_rate_hz,
    size_t max_output_samples
);

/* Releases the sample buffer owned by a decode result. Safe to call on NULL/empty. */
void lp_vorbis_free(float *samples);

/*
 * Lock-free C11 acquire/release atomic helpers for the real-time
 * AVAudioSourceNode single-producer / single-consumer command ring.
 * Perform zero allocations and acquire zero locks.
 */
typedef struct lp_atomic_u32 {
    uint32_t value;
} lp_atomic_u32_t;

uint32_t lp_atomic_u32_load_acquire(const lp_atomic_u32_t *atom);
void lp_atomic_u32_store_release(lp_atomic_u32_t *atom, uint32_t val);
uint32_t lp_atomic_u32_load_relaxed(const lp_atomic_u32_t *atom);
void lp_atomic_u32_store_relaxed(lp_atomic_u32_t *atom, uint32_t val);

#ifdef __cplusplus
}
#endif

#endif /* LINKPOINT_VORBIS_DECODER_H */
