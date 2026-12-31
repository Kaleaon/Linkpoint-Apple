/*
 * LinkpointVorbisDecoder.c — Self-contained C11 RFC 3533 Ogg + Vorbis I decoder
 * for Linkpoint Apple platforms (iOS, macOS, visionOS) and SwiftPM (Linux/macOS).
 *
 * Implements the Xiph.org Vorbis I specification:
 *   - Ogg page framing & multi-page packet reassembly
 *   - LSB-first bitstream reader with strict bounds checks
 *   - Identification, Comment, and Setup headers
 *   - Canonical Huffman codebooks + VQ lookup types 0, 1, 2
 *   - Floor 0 (Bark-scale LSP) and Floor 1 (piecewise linear dB)
 *   - Residue types 0, 1, 2 + channel polar coupling & mapping
 *   - IMDCT + Vorbis slope windowing + overlap-add
 *   - Downmix to mono + linear resampling to 44.1 kHz + 35-second cap
 */

#include "LinkpointVorbisDecoder.h"

#include <math.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

/* ------------------------------------------------------------------------- */
/* Lock-free C11 atomic helpers                                              */
/* ------------------------------------------------------------------------- */

uint32_t lp_atomic_u32_load_acquire(const lp_atomic_u32_t *atom) {
    if (!atom) return 0;
    return atomic_load_explicit((const _Atomic uint32_t *)&atom->value, memory_order_acquire);
}

void lp_atomic_u32_store_release(lp_atomic_u32_t *atom, uint32_t val) {
    if (!atom) return;
    atomic_store_explicit((_Atomic uint32_t *)&atom->value, val, memory_order_release);
}

uint32_t lp_atomic_u32_load_relaxed(const lp_atomic_u32_t *atom) {
    if (!atom) return 0;
    return atomic_load_explicit((const _Atomic uint32_t *)&atom->value, memory_order_relaxed);
}

void lp_atomic_u32_store_relaxed(lp_atomic_u32_t *atom, uint32_t val) {
    if (!atom) return;
    atomic_store_explicit((_Atomic uint32_t *)&atom->value, val, memory_order_relaxed);
}

/* ------------------------------------------------------------------------- */
/* Vorbis I specification constants & tables                                 */
/* ------------------------------------------------------------------------- */

#define LP_MAX_CHANNELS 8
#define LP_MAX_BLOCKSIZE 8192
#define LP_MIN_BLOCKSIZE 64
#define LP_MAX_CODEBOOKS 256
#define LP_MAX_CODEBOOK_FLOATS (256u * 1024u)
#define LP_MAX_TOTAL_CODEBOOK_FLOATS (2u * 1024u * 1024u)
#define LP_MAX_FLOORS 64
#define LP_MAX_RESIDUES 64
#define LP_MAX_MAPPINGS 64
#define LP_MAX_MODES 64
#define LP_MAX_FLOOR1_VALUES 65

static const float kFloor1InverseDbTable[256] = {
    1.0649863e-07f, 1.1341951e-07f, 1.2079015e-07f, 1.2863978e-07f,
    1.3699951e-07f, 1.4590251e-07f, 1.5538408e-07f, 1.6548181e-07f,
    1.7623575e-07f, 1.8768855e-07f, 1.9988561e-07f, 2.1287530e-07f,
    2.2670913e-07f, 2.4144197e-07f, 2.5713223e-07f, 2.7384213e-07f,
    2.9163793e-07f, 3.1059021e-07f, 3.3077411e-07f, 3.5226968e-07f,
    3.7516214e-07f, 3.9954229e-07f, 4.2550680e-07f, 4.5315863e-07f,
    4.8260743e-07f, 5.1396998e-07f, 5.4737065e-07f, 5.8294187e-07f,
    6.2082472e-07f, 6.6116941e-07f, 7.0413592e-07f, 7.4989464e-07f,
    7.9862701e-07f, 8.5052630e-07f, 9.0579828e-07f, 9.6466216e-07f,
    1.0273513e-06f, 1.0941144e-06f, 1.1652161e-06f, 1.2409384e-06f,
    1.3215816e-06f, 1.4074654e-06f, 1.4989305e-06f, 1.5963394e-06f,
    1.7000785e-06f, 1.8105592e-06f, 1.9282195e-06f, 2.0535261e-06f,
    2.1869758e-06f, 2.3290978e-06f, 2.4804557e-06f, 2.6416497e-06f,
    2.8133190e-06f, 2.9961443e-06f, 3.1908506e-06f, 3.3982101e-06f,
    3.6190449e-06f, 3.8542308e-06f, 4.1047004e-06f, 4.3714470e-06f,
    4.6555282e-06f, 4.9580707e-06f, 5.2802740e-06f, 5.6234160e-06f,
    5.9888572e-06f, 6.3780469e-06f, 6.7925283e-06f, 7.2339451e-06f,
    7.7040476e-06f, 8.2047000e-06f, 8.7378876e-06f, 9.3057248e-06f,
    9.9104632e-06f, 1.0554501e-05f, 1.1240392e-05f, 1.1970856e-05f,
    1.2748789e-05f, 1.3577278e-05f, 1.4459606e-05f, 1.5399272e-05f,
    1.6400004e-05f, 1.7465768e-05f, 1.8600792e-05f, 1.9809576e-05f,
    2.1096914e-05f, 2.2467911e-05f, 2.3928002e-05f, 2.5482978e-05f,
    2.7139006e-05f, 2.8902651e-05f, 3.0780908e-05f, 3.2781225e-05f,
    3.4911534e-05f, 3.7180282e-05f, 3.9596466e-05f, 4.2169667e-05f,
    4.4910090e-05f, 4.7828601e-05f, 5.0936773e-05f, 5.4246931e-05f,
    5.7772202e-05f, 6.1526565e-05f, 6.5524908e-05f, 6.9783085e-05f,
    7.4317983e-05f, 7.9147585e-05f, 8.4291040e-05f, 8.9768747e-05f,
    9.5602426e-05f, 0.00010181521f, 0.00010843174f, 0.00011547824f,
    0.00012298267f, 0.00013097477f, 0.00013948625f, 0.00014855085f,
    0.00015820453f, 0.00016848555f, 0.00017943469f, 0.00019109536f,
    0.00020351382f, 0.00021673929f, 0.00023082423f, 0.00024582449f,
    0.00026179955f, 0.00027881276f, 0.00029693158f, 0.00031622787f,
    0.00033677814f, 0.00035866388f, 0.00038197188f, 0.00040679456f,
    0.00043323036f, 0.00046138411f, 0.00049136745f, 0.00052329927f,
    0.00055730621f, 0.00059352311f, 0.00063209358f, 0.00067317058f,
    0.00071691700f, 0.00076350630f, 0.00081312324f, 0.00086596457f,
    0.00092223983f, 0.00098217216f, 0.0010459992f,  0.0011139742f,
    0.0011863665f,  0.0012634633f,  0.0013455702f,  0.0014330129f,
    0.0015261382f,  0.0016253153f,  0.0017309374f,  0.0018434235f,
    0.0019632195f,  0.0020908006f,  0.0022266726f,  0.0023713743f,
    0.0025254795f,  0.0026895994f,  0.0028643847f,  0.0030505286f,
    0.0032487691f,  0.0034598925f,  0.0036847358f,  0.0039241906f,
    0.0041792066f,  0.0044507950f,  0.0047400328f,  0.0050480668f,
    0.0053761186f,  0.0057254891f,  0.0060975636f,  0.0064938176f,
    0.0069158225f,  0.0073652516f,  0.0078438871f,  0.0083536271f,
    0.0088964928f,  0.009474637f,   0.010090352f,   0.010746080f,
    0.011444421f,   0.012188144f,   0.012980198f,   0.013823725f,
    0.014722068f,   0.015678791f,   0.016697687f,   0.017782797f,
    0.018938423f,   0.020169149f,   0.021479854f,   0.022875735f,
    0.024362330f,   0.025945531f,   0.027631618f,   0.029427276f,
    0.031339626f,   0.033376252f,   0.035545228f,   0.037855157f,
    0.040315199f,   0.042935108f,   0.045725273f,   0.048696758f,
    0.051861348f,   0.055231591f,   0.058820850f,   0.062643361f,
    0.066714279f,   0.071049749f,   0.075666962f,   0.080584227f,
    0.085821044f,   0.091398179f,   0.097337747f,   0.10366330f,
    0.11039993f,    0.11757434f,    0.12521498f,    0.13335215f,
    0.14201813f,    0.15124727f,    0.16107617f,    0.17154380f,
    0.18269168f,    0.19456402f,    0.20720788f,    0.22067342f,
    0.23501402f,    0.25028656f,    0.26655159f,    0.28387361f,
    0.30232132f,    0.32196786f,    0.34289114f,    0.36517414f,
    0.38890521f,    0.41417847f,    0.44109412f,    0.46975890f,
    0.50028648f,    0.53279791f,    0.56742212f,    0.60429640f,
    0.64356699f,    0.68538959f,    0.72993007f,    0.77736504f,
    0.82788260f,    0.88168307f,    0.9389798f,     1.0f
};

/* ------------------------------------------------------------------------- */
/* Utility helpers                                                           */
/* ------------------------------------------------------------------------- */

static int ilog_u32(uint32_t v) {
    int ret = 0;
    while (v > 0) {
        ret++;
        v >>= 1;
    }
    return ret;
}

static float vorbis_float32_unpack(uint32_t x) {
    uint32_t mantissa = x & 0x1fffffu;
    uint32_t sign = x & 0x80000000u;
    uint32_t exponent = (x & 0x7fe00000u) >> 21;
    double val = (double)mantissa;
    if (sign) val = -val;
    return (float)ldexp(val, (int)exponent - 788);
}

static uint32_t lookup1_values(uint32_t entries, uint32_t dimensions) {
    if (dimensions == 0 || entries == 0) return 0;
    uint32_t r = (uint32_t)floor(pow((double)entries, 1.0 / (double)dimensions));
    while (1) {
        uint64_t p = 1;
        bool overflow = false;
        for (uint32_t i = 0; i < dimensions; ++i) {
            if (p > (uint64_t)entries / (uint64_t)(r + 1)) {
                overflow = true;
                break;
            }
            p *= (uint64_t)(r + 1);
        }
        if (overflow || p > entries) break;
        r++;
    }
    return r;
}

static uint32_t read_le32(const uint8_t *p) {
    return (uint32_t)p[0]
        | ((uint32_t)p[1] << 8)
        | ((uint32_t)p[2] << 16)
        | ((uint32_t)p[3] << 24);
}

static float sanitize_sample(float v) {
    if (!isfinite(v)) return 0.0f;
    if (v > 1.0f) return 1.0f;
    if (v < -1.0f) return -1.0f;
    return v;
}

/* ------------------------------------------------------------------------- */
/* LSB-first Bit Reader                                                      */
/* ------------------------------------------------------------------------- */

typedef struct lp_bitreader {
    const uint8_t *data;
    size_t size;
    size_t byte_pos;
    int bit_pos;
    bool eof;
} lp_bitreader_t;

static void br_init(lp_bitreader_t *br, const uint8_t *data, size_t size) {
    br->data = data;
    br->size = size;
    br->byte_pos = 0;
    br->bit_pos = 0;
    br->eof = false;
}

static uint32_t br_read_bits(lp_bitreader_t *br, int n) {
    if (n <= 0) return 0;
    if (n > 32) {
        br->eof = true;
        return 0;
    }
    uint32_t out = 0;
    int shift = 0;
    while (n > 0) {
        if (br->byte_pos >= br->size) {
            br->eof = true;
            return out;
        }
        int avail = 8 - br->bit_pos;
        int take = n < avail ? n : avail;
        uint32_t mask = (take == 8) ? 0xffu : ((1u << take) - 1u);
        uint32_t bits = ((uint32_t)br->data[br->byte_pos] >> br->bit_pos) & mask;
        out |= (bits << shift);
        br->bit_pos += take;
        if (br->bit_pos >= 8) {
            br->bit_pos = 0;
            br->byte_pos++;
        }
        shift += take;
        n -= take;
    }
    return out;
}

static int br_read_bit(lp_bitreader_t *br) {
    if (br->byte_pos >= br->size) {
        br->eof = true;
        return 0;
    }
    int bit = (br->data[br->byte_pos] >> br->bit_pos) & 1;
    br->bit_pos++;
    if (br->bit_pos >= 8) {
        br->bit_pos = 0;
        br->byte_pos++;
    }
    return bit;
}

/* ------------------------------------------------------------------------- */
/* Vorbis Codebook (Canonical Huffman + VQ)                                  */
/* ------------------------------------------------------------------------- */

typedef struct lp_huff_node {
    int32_t left;   /* >= 0: child index; < 0: -(symbol + 1); 0: unassigned */
    int32_t right;
} lp_huff_node_t;

typedef struct lp_codebook {
    uint32_t dimensions;
    uint32_t entries;
    uint8_t lookup_type;
    float *multiplicands; /* Pre-expanded [entries * dimensions] for VQ */
    lp_huff_node_t *nodes;
    uint32_t node_count;
    int32_t single_symbol; /* >= 0 if single-entry degenerate codebook */
    bool valid;
} lp_codebook_t;

static void codebook_free(lp_codebook_t *cb) {
    free(cb->multiplicands);
    free(cb->nodes);
    memset(cb, 0, sizeof(*cb));
}

static bool codebook_build_tree(
    lp_codebook_t *cb,
    const uint8_t *lengths,
    uint32_t entries,
    uint32_t *active_out
) {
    uint32_t active = 0;
    int32_t last_active = -1;
    for (uint32_t i = 0; i < entries; ++i) {
        if (lengths[i] > 0) {
            if (lengths[i] > 32) return false;
            active++;
            last_active = (int32_t)i;
        }
    }
    if (active_out) *active_out = active;
    if (active == 0) {
        cb->single_symbol = -1;
        cb->valid = true;
        return true;
    }
    if (active == 1) {
        cb->single_symbol = last_active;
        cb->valid = true;
        return true;
    }
    cb->single_symbol = -1;

    /* Allocate binary trie: at most (active * 32) nodes, practically <= 2*active + 64. */
    uint32_t cap = active * 2 + 64;
    cb->nodes = (lp_huff_node_t *)calloc(cap, sizeof(lp_huff_node_t));
    if (!cb->nodes) return false;
    cb->node_count = 1; /* root = 0 */

    /* Vorbis I section 3.2.1 canonical codeword assignment via marker array. */
    uint32_t marker[33];
    memset(marker, 0, sizeof(marker));
    bool has_code = false;

    for (uint32_t i = 0; i < entries; ++i) {
        uint8_t len = lengths[i];
        if (len == 0) continue;

        uint32_t code = 0;
        if (!has_code) {
            code = 0;
            has_code = true;
            for (uint8_t l = 1; l <= len; ++l) {
                marker[l] = 1u << (len - l);
            }
        } else {
            uint32_t entry = marker[len];
            if (len < 32 && (entry >> len) != 0) {
                return false; /* Overspecified Huffman tree */
            }
            code = entry;
            for (int l = (int)len; l >= 1; --l) {
                if (marker[l] & 1u) {
                    if (l == 1) {
                        marker[1]++;
                    } else {
                        marker[l] = marker[l - 1] << 1;
                    }
                    break;
                }
                marker[l]++;
            }
            for (int l = (int)len + 1; l <= 32; ++l) {
                if ((marker[l] >> 1) == entry) {
                    entry = marker[l];
                    marker[l] = marker[l - 1] << 1;
                } else {
                    break;
                }
            }
        }

        /* Insert codeword into LSB-first trie (MSB of canonical code is read first in Vorbis). */
        int32_t cur = 0;
        for (int b = (int)len - 1; b >= 0; --b) {
            int bit = (int)((code >> b) & 1u);
            if (b == 0) {
                if (bit == 0) {
                    if (cb->nodes[cur].left != 0) return false;
                    cb->nodes[cur].left = -((int32_t)i + 1);
                } else {
                    if (cb->nodes[cur].right != 0) return false;
                    cb->nodes[cur].right = -((int32_t)i + 1);
                }
            } else {
                int32_t next = (bit == 0) ? cb->nodes[cur].left : cb->nodes[cur].right;
                if (next < 0) return false; /* Prefix collision */
                if (next == 0) {
                    if (cb->node_count >= cap) {
                        uint32_t new_cap = cap * 2;
                        lp_huff_node_t *grown = (lp_huff_node_t *)realloc(cb->nodes, new_cap * sizeof(lp_huff_node_t));
                        if (!grown) return false;
                        memset(grown + cap, 0, (new_cap - cap) * sizeof(lp_huff_node_t));
                        cb->nodes = grown;
                        cap = new_cap;
                    }
                    next = (int32_t)cb->node_count++;
                    if (bit == 0) cb->nodes[cur].left = next;
                    else cb->nodes[cur].right = next;
                }
                cur = next;
            }
        }
    }

    cb->valid = true;
    return true;
}

static int32_t codebook_decode_scalar(const lp_codebook_t *cb, lp_bitreader_t *br) {
    if (!cb || !cb->valid) return -1;
    if (cb->single_symbol >= 0) return cb->single_symbol;
    if (!cb->nodes || cb->node_count == 0) return -1;

    int32_t cur = 0;
    while (1) {
        if (br->eof) return -1;
        int bit = br_read_bit(br);
        int32_t next = (bit == 0) ? cb->nodes[cur].left : cb->nodes[cur].right;
        if (next == 0) return -1;
        if (next < 0) return (-next) - 1;
        cur = next;
    }
}

static bool codebook_parse(
    lp_codebook_t *cb,
    lp_bitreader_t *br,
    size_t remaining_float_budget,
    size_t *allocated_floats_out
) {
    memset(cb, 0, sizeof(*cb));
    if (allocated_floats_out) *allocated_floats_out = 0;
    uint32_t sync = br_read_bits(br, 24);
    if (br->eof || sync != 0x564342u) return false;

    cb->dimensions = br_read_bits(br, 16);
    cb->entries = br_read_bits(br, 24);
    if (br->eof || cb->entries == 0 || cb->entries > 65536u || cb->dimensions > 256u) {
        return false;
    }

    uint8_t *lengths = (uint8_t *)calloc(cb->entries, 1);
    if (!lengths) return false;

    int ordered = br_read_bit(br);
    if (!ordered) {
        int sparse = br_read_bit(br);
        for (uint32_t i = 0; i < cb->entries; ++i) {
            if (sparse) {
                int flag = br_read_bit(br);
                if (flag) {
                    lengths[i] = (uint8_t)(br_read_bits(br, 5) + 1);
                } else {
                    lengths[i] = 0;
                }
            } else {
                lengths[i] = (uint8_t)(br_read_bits(br, 5) + 1);
            }
            if (br->eof) {
                free(lengths);
                return false;
            }
        }
    } else {
        uint32_t cur_entry = 0;
        uint8_t cur_len = (uint8_t)(br_read_bits(br, 5) + 1);
        while (cur_entry < cb->entries) {
            int bits = ilog_u32(cb->entries - cur_entry);
            uint32_t num = br_read_bits(br, bits);
            if (br->eof || cur_entry + num > cb->entries || cur_len > 32) {
                free(lengths);
                return false;
            }
            for (uint32_t j = 0; j < num; ++j) {
                lengths[cur_entry++] = cur_len;
            }
            cur_len++;
        }
    }

    uint32_t active_entries = 0;
    if (!codebook_build_tree(cb, lengths, cb->entries, &active_entries)) {
        free(lengths);
        codebook_free(cb);
        return false;
    }

    cb->lookup_type = (uint8_t)br_read_bits(br, 4);
    if (br->eof || cb->lookup_type > 2) {
        free(lengths);
        codebook_free(cb);
        return false;
    }

    if (cb->lookup_type == 1 || cb->lookup_type == 2) {
        float min_val = vorbis_float32_unpack(br_read_bits(br, 32));
        float delta_val = vorbis_float32_unpack(br_read_bits(br, 32));
        uint32_t value_bits = br_read_bits(br, 4) + 1;
        int sequence_p = br_read_bit(br);
        if (br->eof || cb->dimensions == 0) {
            free(lengths);
            codebook_free(cb);
            return false;
        }

        if ((size_t)cb->entries > SIZE_MAX / (size_t)cb->dimensions) {
            free(lengths);
            codebook_free(cb);
            return false;
        }
        size_t total_floats = (size_t)cb->entries * (size_t)cb->dimensions;
        if (total_floats > LP_MAX_CODEBOOK_FLOATS) {
            free(lengths);
            codebook_free(cb);
            return false;
        }

        uint32_t lookup_vals = (cb->lookup_type == 1)
            ? lookup1_values(cb->entries, cb->dimensions)
            : (uint32_t)total_floats;

        if (lookup_vals > (1u << 20)) {
            free(lengths);
            codebook_free(cb);
            return false;
        }

        if (active_entries == 0) {
            /* No Huffman symbol can ever be decoded; consume VQ bits to keep
             * subsequent codebooks bit-aligned without allocating multiplicands. */
            for (uint32_t i = 0; i < lookup_vals; ++i) {
                (void)br_read_bits(br, (int)value_bits);
                if (br->eof) {
                    free(lengths);
                    codebook_free(cb);
                    return false;
                }
            }
            free(lengths);
            return true;
        }

        if (total_floats > remaining_float_budget) {
            free(lengths);
            codebook_free(cb);
            return false;
        }

        uint32_t *quant = (uint32_t *)calloc(lookup_vals ? lookup_vals : 1, sizeof(uint32_t));
        if (!quant) {
            free(lengths);
            codebook_free(cb);
            return false;
        }
        for (uint32_t i = 0; i < lookup_vals; ++i) {
            quant[i] = br_read_bits(br, (int)value_bits);
            if (br->eof) {
                free(quant);
                free(lengths);
                codebook_free(cb);
                return false;
            }
        }

        cb->multiplicands = (float *)calloc(total_floats, sizeof(float));
        if (!cb->multiplicands) {
            free(quant);
            free(lengths);
            codebook_free(cb);
            return false;
        }
        if (allocated_floats_out) {
            *allocated_floats_out = total_floats;
        }

        if (cb->lookup_type == 1) {
            for (uint32_t e = 0; e < cb->entries; ++e) {
                float last = 0.0f;
                uint32_t idx_div = 1;
                for (uint32_t d = 0; d < cb->dimensions; ++d) {
                    uint32_t offset = (lookup_vals > 0) ? ((e / idx_div) % lookup_vals) : 0;
                    float val = (float)quant[offset] * delta_val + min_val + last;
                    cb->multiplicands[(size_t)e * cb->dimensions + d] = val;
                    if (sequence_p) last = val;
                    idx_div *= (lookup_vals > 0 ? lookup_vals : 1);
                }
            }
        } else {
            for (uint32_t e = 0; e < cb->entries; ++e) {
                float last = 0.0f;
                for (uint32_t d = 0; d < cb->dimensions; ++d) {
                    uint32_t offset = e * cb->dimensions + d;
                    float val = (float)quant[offset] * delta_val + min_val + last;
                    cb->multiplicands[offset] = val;
                    if (sequence_p) last = val;
                }
            }
        }
        free(quant);
    }

    free(lengths);
    return true;
}

/* ------------------------------------------------------------------------- */
/* Vorbis Floors (Type 0 & Type 1)                                           */
/* ------------------------------------------------------------------------- */

typedef struct lp_floor0 {
    uint8_t order;
    uint16_t rate;
    uint16_t bark_map_size;
    uint8_t amplitude_bits;
    uint8_t amplitude_offset;
    uint8_t number_of_books;
    uint8_t book_list[16];
} lp_floor0_t;

typedef struct lp_floor1 {
    uint8_t partitions;
    uint8_t partition_class_list[32];
    uint8_t class_dimensions[16];
    uint8_t class_subclasses[16];
    uint8_t class_masterbooks[16];
    int16_t subclass_books[16][8];
    uint8_t multiplier;
    uint8_t rangebits;
    uint16_t x_list[LP_MAX_FLOOR1_VALUES];
    uint8_t sorted_order[LP_MAX_FLOOR1_VALUES];
    uint8_t low_neighbor[LP_MAX_FLOOR1_VALUES];
    uint8_t high_neighbor[LP_MAX_FLOOR1_VALUES];
    uint8_t values;
} lp_floor1_t;

typedef struct lp_floor {
    uint16_t type;
    union {
        lp_floor0_t f0;
        lp_floor1_t f1;
    } u;
} lp_floor_t;

static int floor1_render_point(int x0, int y0, int x1, int y1, int x) {
    int dy = y1 - y0;
    int adx = x1 - x0;
    int ady = dy < 0 ? -dy : dy;
    int err = ady * (x - x0);
    int off = adx != 0 ? (err / adx) : 0;
    return dy < 0 ? (y0 - off) : (y0 + off);
}

static void floor1_render_line(int x0, int y0, int x1, int y1, float *out, int n) {
    int dy = y1 - y0;
    int adx = x1 - x0;
    int ady = dy < 0 ? -dy : dy;
    if (adx <= 0) return;
    int base = dy / adx;
    int sy = (dy < 0) ? (base - 1) : (base + 1);
    int x = x0;
    int y = y0;
    int err = 0;
    ady -= (base < 0 ? -base : base) * adx;

    if (x >= 0 && x < n) {
        int yc = y < 0 ? 0 : (y > 255 ? 255 : y);
        out[x] *= kFloor1InverseDbTable[yc];
    }
    for (x = x0 + 1; x < x1 && x < n; ++x) {
        err += ady;
        if (err >= adx) {
            err -= adx;
            y += sy;
        } else {
            y += base;
        }
        if (x >= 0) {
            int yc = y < 0 ? 0 : (y > 255 ? 255 : y);
            out[x] *= kFloor1InverseDbTable[yc];
        }
    }
}

/* ------------------------------------------------------------------------- */
/* Vorbis Residue (Types 0, 1, 2), Mapping, Mode                             */
/* ------------------------------------------------------------------------- */

typedef struct lp_residue {
    uint16_t type;
    uint32_t begin;
    uint32_t end;
    uint32_t partition_size;
    uint8_t classifications;
    uint8_t classbook;
    uint8_t cascade[64];
    int16_t books[64][8];
} lp_residue_t;

typedef struct lp_mapping {
    uint8_t submaps;
    uint16_t coupling_steps;
    uint8_t magnitude[256];
    uint8_t angle[256];
    uint8_t mux[LP_MAX_CHANNELS];
    uint8_t submap_floor[16];
    uint8_t submap_residue[16];
} lp_mapping_t;

typedef struct lp_mode {
    uint8_t blockflag;
    uint8_t mapping;
} lp_mode_t;

/* ------------------------------------------------------------------------- */
/* Vorbis Decoder State                                                      */
/* ------------------------------------------------------------------------- */

typedef struct lp_vorbis_state {
    uint8_t channels;
    uint32_t sample_rate;
    uint32_t blocksize[2];

    uint32_t codebook_count;
    lp_codebook_t *codebooks;

    uint32_t floor_count;
    lp_floor_t floors[LP_MAX_FLOORS];

    uint32_t residue_count;
    lp_residue_t residues[LP_MAX_RESIDUES];

    uint32_t mapping_count;
    lp_mapping_t mappings[LP_MAX_MAPPINGS];

    uint32_t mode_count;
    lp_mode_t modes[LP_MAX_MODES];

    /* Overlap-add state per channel */
    bool has_prev_block;
    uint32_t prev_blocksize;
    float *prev_right[LP_MAX_CHANNELS];

    /* Scratch buffers (allocated once for blocksize[1]) */
    float *channel_buf[LP_MAX_CHANNELS];
    float *imdct_tmp;
    float *window[2];

    /* Floor decode scratch */
    int floor1_y[LP_MAX_CHANNELS][LP_MAX_FLOOR1_VALUES];
    bool floor_nonzero[LP_MAX_CHANNELS];
    float floor0_lsp[LP_MAX_CHANNELS][256];
    float floor0_amp[LP_MAX_CHANNELS];
} lp_vorbis_state_t;

static void state_free(lp_vorbis_state_t *st) {
    if (st->codebooks) {
        for (uint32_t i = 0; i < st->codebook_count; ++i) {
            codebook_free(&st->codebooks[i]);
        }
        free(st->codebooks);
    }
    for (int ch = 0; ch < LP_MAX_CHANNELS; ++ch) {
        free(st->prev_right[ch]);
        free(st->channel_buf[ch]);
    }
    free(st->imdct_tmp);
    free(st->window[0]);
    free(st->window[1]);
    memset(st, 0, sizeof(*st));
}

static bool state_init_windows(lp_vorbis_state_t *st) {
    for (int w = 0; w < 2; ++w) {
        uint32_t half = st->blocksize[w] / 2;
        st->window[w] = (float *)malloc(half * sizeof(float));
        if (!st->window[w]) return false;
        for (uint32_t i = 0; i < half; ++i) {
            double s = sin(((double)i + 0.5) / (double)half * (M_PI * 0.5));
            st->window[w][i] = (float)sin(M_PI * 0.5 * s * s);
        }
    }
    uint32_t max_n = st->blocksize[1];
    st->imdct_tmp = (float *)malloc(max_n * sizeof(float));
    if (!st->imdct_tmp) return false;
    for (uint8_t ch = 0; ch < st->channels; ++ch) {
        st->channel_buf[ch] = (float *)calloc(max_n, sizeof(float));
        st->prev_right[ch] = (float *)calloc(max_n / 2, sizeof(float));
        if (!st->channel_buf[ch] || !st->prev_right[ch]) return false;
    }
    return true;
}

/* ------------------------------------------------------------------------- */
/* Fast O(N log N) IMDCT via radix-2 complex FFT                             */
/* ------------------------------------------------------------------------- */

static void fft_radix2(float *re, float *im, uint32_t n) {
    /* Bit-reversal permutation */
    for (uint32_t i = 1, j = 0; i < n; ++i) {
        uint32_t bit = n >> 1;
        for (; j & bit; bit >>= 1) {
            j ^= bit;
        }
        j ^= bit;
        if (i < j) {
            float tr = re[i]; re[i] = re[j]; re[j] = tr;
            float ti = im[i]; im[i] = im[j]; im[j] = ti;
        }
    }
    /* Cooley-Tukey butterflies (forward sign: exp(-i * 2*pi*k/len)) */
    for (uint32_t len = 2; len <= n; len <<= 1) {
        double ang = -2.0 * M_PI / (double)len;
        float wlen_r = (float)cos(ang);
        float wlen_i = (float)sin(ang);
        uint32_t half = len >> 1;
        for (uint32_t i = 0; i < n; i += len) {
            float wr = 1.0f;
            float wi = 0.0f;
            for (uint32_t j = 0; j < half; ++j) {
                uint32_t u = i + j;
                uint32_t v = u + half;
                float vr = re[v] * wr - im[v] * wi;
                float vi = re[v] * wi + im[v] * wr;
                re[v] = re[u] - vr;
                im[v] = im[u] - vi;
                re[u] += vr;
                im[u] += vi;
                float nwr = wr * wlen_r - wi * wlen_i;
                wi = wr * wlen_i + wi * wlen_r;
                wr = nwr;
            }
        }
    }
}

/*
 * Vorbis I IMDCT (section 4.3.6):
 *   y[n] = sum_{k=0}^{N/2 - 1} X[k] * cos(pi / (2*N) * (2*n + 1 + N/2) * (2*k + 1))
 * Computed via N/4-point complex FFT pre/post-twiddle (O(N log N)).
 */
static void vorbis_imdct(float *buf, uint32_t n, float *scratch) {
    uint32_t n2 = n >> 1;
    uint32_t n4 = n >> 2;
    uint32_t n8 = n >> 3;
    float *re = scratch;
    float *im = scratch + n4;

    /* Pre-twiddle: pack N/2 real spectrum values into N/4 complex values. */
    double pi_over_n = M_PI / (double)n;
    for (uint32_t k = 0; k < n4; ++k) {
        float x0 = buf[2 * k];
        float x1 = buf[n2 - 1 - 2 * k];
        double angle = pi_over_n * (2.0 * (double)k + 0.5);
        float c = (float)cos(angle);
        float s = (float)sin(angle);
        re[k] = x0 * c + x1 * s;
        im[k] = x1 * c - x0 * s;
    }

    fft_radix2(re, im, n4);

    /* Post-twiddle & unfold into N time-domain samples. */
    float *out = buf;
    /* Temporary storage in second half of scratch (n/2 floats available since scratch has n floats). */
    float *z_r = scratch + n2;
    float *z_i = z_r + n4;
    for (uint32_t k = 0; k < n4; ++k) {
        double angle = pi_over_n * (2.0 * (double)k + 0.5);
        float c = (float)cos(angle);
        float s = (float)sin(angle);
        /* Note: scale factor 2.0 matches Vorbis unnormalized IMDCT convention. */
        z_r[k] = 2.0f * (re[k] * c + im[k] * s);
        z_i[k] = 2.0f * (im[k] * c - re[k] * s);
    }

    /* Unfold quadrants per standard IMDCT symmetry:
     *   out[n/4 + 2k]     =  z_r[k]   (after offset)
     * Let's map exact indices for n in [0..N-1]:
     * Using Vorbis IMDCT phase shift (2n + 1 + N/2):
     */
    for (uint32_t k = 0; k < n8; ++k) {
        out[n4 - 1 - 2 * k]     = -z_i[n8 + k];
        out[n4 + 2 * k]         =  z_i[n8 + k];
        out[n4 - 2 - 2 * k]     = -z_r[n8 - 1 - k];
        out[n4 + 1 + 2 * k]     =  z_r[n8 - 1 - k];

        out[3 * n4 - 1 - 2 * k] =  z_r[n8 + k];
        out[3 * n4 + 2 * k]     =  z_r[n8 + k];
        out[3 * n4 - 2 - 2 * k] = -z_i[n8 - 1 - k];
        out[3 * n4 + 1 + 2 * k] = -z_i[n8 - 1 - k];
    }
    /* First and last quarters follow even/odd symmetry around N/4 and 3N/4. */
    for (uint32_t k = 0; k < n4; ++k) {
        out[k] = -out[n2 - 1 - k];
        out[n - 1 - k] = out[n2 + k];
    }
}

/* ------------------------------------------------------------------------- */
/* Header Parsing (Identification, Comment, Setup)                           */
/* ------------------------------------------------------------------------- */

static bool parse_id_header(lp_vorbis_state_t *st, const uint8_t *pkt, size_t len) {
    if (len < 30) return false;
    if (pkt[0] != 1 || memcmp(pkt + 1, "vorbis", 6) != 0) return false;
    uint32_t version = read_le32(pkt + 7);
    if (version != 0) return false;
    uint8_t channels = pkt[11];
    uint32_t sample_rate = read_le32(pkt + 12);
    if (channels == 0 || channels > LP_MAX_CHANNELS || sample_rate == 0 || sample_rate > 192000u) {
        return false;
    }
    uint8_t bs = pkt[28];
    uint32_t bs0 = 1u << (bs & 0x0fu);
    uint32_t bs1 = 1u << ((bs >> 4) & 0x0fu);
    if (bs0 < LP_MIN_BLOCKSIZE || bs1 > LP_MAX_BLOCKSIZE || bs0 > bs1) {
        return false;
    }
    if ((pkt[29] & 1u) == 0) return false; /* Framing flag */

    st->channels = channels;
    st->sample_rate = sample_rate;
    st->blocksize[0] = bs0;
    st->blocksize[1] = bs1;
    return true;
}

static bool parse_comment_header(const uint8_t *pkt, size_t len) {
    if (len < 7) return false;
    return pkt[0] == 3 && memcmp(pkt + 1, "vorbis", 6) == 0;
}

static bool parse_setup_header(lp_vorbis_state_t *st, const uint8_t *pkt, size_t len) {
    if (len < 7 || pkt[0] != 5 || memcmp(pkt + 1, "vorbis", 6) != 0) return false;
    lp_bitreader_t br;
    br_init(&br, pkt + 7, len - 7);

    /* 1. Codebooks */
    st->codebook_count = br_read_bits(&br, 8) + 1;
    if (br.eof || st->codebook_count > LP_MAX_CODEBOOKS) return false;
    st->codebooks = (lp_codebook_t *)calloc(st->codebook_count, sizeof(lp_codebook_t));
    if (!st->codebooks) return false;
    size_t total_codebook_floats = 0;
    for (uint32_t i = 0; i < st->codebook_count; ++i) {
        size_t remaining_floats = LP_MAX_TOTAL_CODEBOOK_FLOATS - total_codebook_floats;
        size_t book_floats = 0;
        if (!codebook_parse(&st->codebooks[i], &br, remaining_floats, &book_floats)) return false;
        total_codebook_floats += book_floats;
    }

    /* 2. Time domain transforms */
    uint32_t time_count = br_read_bits(&br, 6) + 1;
    for (uint32_t i = 0; i < time_count; ++i) {
        if (br_read_bits(&br, 16) != 0 || br.eof) return false;
    }

    /* 3. Floors */
    st->floor_count = br_read_bits(&br, 6) + 1;
    if (br.eof || st->floor_count > LP_MAX_FLOORS) return false;
    for (uint32_t i = 0; i < st->floor_count; ++i) {
        lp_floor_t *fl = &st->floors[i];
        fl->type = (uint16_t)br_read_bits(&br, 16);
        if (fl->type == 0) {
            lp_floor0_t *f0 = &fl->u.f0;
            f0->order = (uint8_t)br_read_bits(&br, 8);
            f0->rate = (uint16_t)br_read_bits(&br, 16);
            f0->bark_map_size = (uint16_t)br_read_bits(&br, 16);
            f0->amplitude_bits = (uint8_t)br_read_bits(&br, 6);
            f0->amplitude_offset = (uint8_t)br_read_bits(&br, 8);
            f0->number_of_books = (uint8_t)(br_read_bits(&br, 4) + 1);
            if (br.eof || f0->number_of_books > 16) return false;
            for (uint8_t b = 0; b < f0->number_of_books; ++b) {
                f0->book_list[b] = (uint8_t)br_read_bits(&br, 8);
                if (f0->book_list[b] >= st->codebook_count) return false;
            }
        } else if (fl->type == 1) {
            lp_floor1_t *f1 = &fl->u.f1;
            f1->partitions = (uint8_t)br_read_bits(&br, 5);
            if (f1->partitions > 32) return false;
            int max_class = -1;
            for (uint8_t p = 0; p < f1->partitions; ++p) {
                f1->partition_class_list[p] = (uint8_t)br_read_bits(&br, 4);
                if ((int)f1->partition_class_list[p] > max_class) {
                    max_class = (int)f1->partition_class_list[p];
                }
            }
            for (int c = 0; c <= max_class; ++c) {
                f1->class_dimensions[c] = (uint8_t)(br_read_bits(&br, 3) + 1);
                f1->class_subclasses[c] = (uint8_t)br_read_bits(&br, 2);
                if (f1->class_subclasses[c] != 0) {
                    f1->class_masterbooks[c] = (uint8_t)br_read_bits(&br, 8);
                    if (f1->class_masterbooks[c] >= st->codebook_count) return false;
                }
                int sub_count = 1 << f1->class_subclasses[c];
                for (int s = 0; s < sub_count; ++s) {
                    int16_t bk = (int16_t)((int32_t)br_read_bits(&br, 8) - 1);
                    if (bk >= (int32_t)st->codebook_count) return false;
                    f1->subclass_books[c][s] = bk;
                }
            }
            f1->multiplier = (uint8_t)(br_read_bits(&br, 2) + 1);
            f1->rangebits = (uint8_t)br_read_bits(&br, 4);
            f1->x_list[0] = 0;
            f1->x_list[1] = (uint16_t)(1u << f1->rangebits);
            uint8_t vals = 2;
            for (uint8_t p = 0; p < f1->partitions; ++p) {
                uint8_t c = f1->partition_class_list[p];
                uint8_t dim = f1->class_dimensions[c];
                if (vals + dim > LP_MAX_FLOOR1_VALUES) return false;
                for (uint8_t d = 0; d < dim; ++d) {
                    f1->x_list[vals++] = (uint16_t)br_read_bits(&br, f1->rangebits);
                }
            }
            if (br.eof) return false;
            f1->values = vals;
            /* Precompute sorted order & low/high neighbors. */
            for (uint8_t k = 0; k < vals; ++k) f1->sorted_order[k] = k;
            for (uint8_t a = 0; a < vals; ++a) {
                for (uint8_t b = a + 1; b < vals; ++b) {
                    if (f1->x_list[f1->sorted_order[b]] < f1->x_list[f1->sorted_order[a]]) {
                        uint8_t tmp = f1->sorted_order[a];
                        f1->sorted_order[a] = f1->sorted_order[b];
                        f1->sorted_order[b] = tmp;
                    }
                }
            }
            for (uint8_t k = 2; k < vals; ++k) {
                uint16_t xk = f1->x_list[k];
                uint8_t lo = 0;
                uint8_t hi = 1;
                for (uint8_t j = 0; j < k; ++j) {
                    uint16_t xj = f1->x_list[j];
                    if (xj < xk && xj > f1->x_list[lo]) lo = j;
                    if (xj > xk && xj < f1->x_list[hi]) hi = j;
                }
                f1->low_neighbor[k] = lo;
                f1->high_neighbor[k] = hi;
            }
        } else {
            return false;
        }
    }

    /* 4. Residues */
    st->residue_count = br_read_bits(&br, 6) + 1;
    if (br.eof || st->residue_count > LP_MAX_RESIDUES) return false;
    for (uint32_t i = 0; i < st->residue_count; ++i) {
        lp_residue_t *res = &st->residues[i];
        res->type = (uint16_t)br_read_bits(&br, 16);
        if (res->type > 2) return false;
        res->begin = br_read_bits(&br, 24);
        res->end = br_read_bits(&br, 24);
        res->partition_size = br_read_bits(&br, 24) + 1;
        res->classifications = (uint8_t)(br_read_bits(&br, 6) + 1);
        res->classbook = (uint8_t)br_read_bits(&br, 8);
        if (br.eof || res->classifications > 64 || res->classbook >= st->codebook_count) {
            return false;
        }
        for (uint8_t c = 0; c < res->classifications; ++c) {
            uint8_t low = (uint8_t)br_read_bits(&br, 3);
            uint8_t high = br_read_bit(&br) ? (uint8_t)br_read_bits(&br, 5) : 0;
            res->cascade[c] = (uint8_t)((high << 3) | low);
        }
        for (uint8_t c = 0; c < res->classifications; ++c) {
            for (int b = 0; b < 8; ++b) {
                if (res->cascade[c] & (1u << b)) {
                    uint8_t bk = (uint8_t)br_read_bits(&br, 8);
                    if (bk >= st->codebook_count) return false;
                    res->books[c][b] = (int16_t)bk;
                } else {
                    res->books[c][b] = -1;
                }
            }
        }
        if (br.eof) return false;
    }

    /* 5. Mappings */
    st->mapping_count = br_read_bits(&br, 6) + 1;
    if (br.eof || st->mapping_count > LP_MAX_MAPPINGS) return false;
    for (uint32_t i = 0; i < st->mapping_count; ++i) {
        lp_mapping_t *mp = &st->mappings[i];
        if (br_read_bits(&br, 16) != 0) return false;
        mp->submaps = br_read_bit(&br) ? (uint8_t)(br_read_bits(&br, 4) + 1) : 1;
        if (br_read_bit(&br)) {
            mp->coupling_steps = (uint16_t)(br_read_bits(&br, 8) + 1);
            int ch_bits = ilog_u32((uint32_t)st->channels - 1);
            for (uint16_t s = 0; s < mp->coupling_steps; ++s) {
                mp->magnitude[s] = (uint8_t)br_read_bits(&br, ch_bits);
                mp->angle[s] = (uint8_t)br_read_bits(&br, ch_bits);
                if (mp->magnitude[s] >= st->channels || mp->angle[s] >= st->channels ||
                    mp->magnitude[s] == mp->angle[s]) {
                    return false;
                }
            }
        } else {
            mp->coupling_steps = 0;
        }
        if (br_read_bits(&br, 2) != 0) return false;
        if (mp->submaps > 1) {
            for (uint8_t ch = 0; ch < st->channels; ++ch) {
                mp->mux[ch] = (uint8_t)br_read_bits(&br, 4);
                if (mp->mux[ch] >= mp->submaps) return false;
            }
        } else {
            memset(mp->mux, 0, sizeof(mp->mux));
        }
        for (uint8_t sm = 0; sm < mp->submaps; ++sm) {
            (void)br_read_bits(&br, 8); /* reserved time config */
            mp->submap_floor[sm] = (uint8_t)br_read_bits(&br, 8);
            mp->submap_residue[sm] = (uint8_t)br_read_bits(&br, 8);
            if (mp->submap_floor[sm] >= st->floor_count ||
                mp->submap_residue[sm] >= st->residue_count) {
                return false;
            }
        }
        if (br.eof) return false;
    }

    /* 6. Modes */
    st->mode_count = br_read_bits(&br, 6) + 1;
    if (br.eof || st->mode_count > LP_MAX_MODES) return false;
    for (uint32_t i = 0; i < st->mode_count; ++i) {
        st->modes[i].blockflag = (uint8_t)br_read_bit(&br);
        uint32_t windowtype = br_read_bits(&br, 16);
        uint32_t transformtype = br_read_bits(&br, 16);
        st->modes[i].mapping = (uint8_t)br_read_bits(&br, 8);
        if (br.eof || windowtype != 0 || transformtype != 0 ||
            st->modes[i].mapping >= st->mapping_count) {
            return false;
        }
    }

    if (br_read_bit(&br) != 1 || br.eof) return false; /* Framing flag */
    return state_init_windows(st);
}

/* ------------------------------------------------------------------------- */
/* Audio Packet Decoding                                                     */
/* ------------------------------------------------------------------------- */

static void decode_floor1_channel(
    lp_vorbis_state_t *st,
    const lp_floor1_t *f1,
    lp_bitreader_t *br,
    uint8_t ch
) {
    int nonzero = br_read_bit(br);
    if (!nonzero || br->eof) {
        st->floor_nonzero[ch] = false;
        return;
    }
    st->floor_nonzero[ch] = true;
    static const int kRange[4] = { 256, 128, 86, 64 };
    int range = kRange[f1->multiplier - 1];
    int bits = ilog_u32((uint32_t)(range - 1));
    int *y = st->floor1_y[ch];
    y[0] = (int)br_read_bits(br, bits);
    y[1] = (int)br_read_bits(br, bits);

    uint8_t offset = 2;
    for (uint8_t p = 0; p < f1->partitions; ++p) {
        uint8_t c = f1->partition_class_list[p];
        uint8_t cdim = f1->class_dimensions[c];
        uint8_t cbits = f1->class_subclasses[c];
        uint32_t csub = (1u << cbits) - 1u;
        uint32_t cval = 0;
        if (cbits > 0) {
            int32_t s = codebook_decode_scalar(&st->codebooks[f1->class_masterbooks[c]], br);
            if (s < 0) {
                st->floor_nonzero[ch] = false;
                return;
            }
            cval = (uint32_t)s;
        }
        for (uint8_t d = 0; d < cdim; ++d) {
            int16_t book = f1->subclass_books[c][cval & csub];
            cval >>= cbits;
            if (book >= 0) {
                int32_t s = codebook_decode_scalar(&st->codebooks[book], br);
                y[offset + d] = (s >= 0) ? (int)s : 0;
            } else {
                y[offset + d] = 0;
            }
        }
        offset = (uint8_t)(offset + cdim);
    }
}

static void apply_floor1_curve(
    lp_vorbis_state_t *st,
    const lp_floor1_t *f1,
    uint8_t ch,
    float *out,
    uint32_t n2
) {
    static const int kRange[4] = { 256, 128, 86, 64 };
    int range = kRange[f1->multiplier - 1];
    int final_y[LP_MAX_FLOOR1_VALUES];
    bool step2[LP_MAX_FLOOR1_VALUES];
    memset(step2, 0, sizeof(step2));
    final_y[0] = st->floor1_y[ch][0];
    final_y[1] = st->floor1_y[ch][1];
    step2[0] = true;
    step2[1] = true;

    for (uint8_t i = 2; i < f1->values; ++i) {
        uint8_t lo = f1->low_neighbor[i];
        uint8_t hi = f1->high_neighbor[i];
        int pred = floor1_render_point(
            f1->x_list[lo], final_y[lo],
            f1->x_list[hi], final_y[hi],
            f1->x_list[i]
        );
        int val = st->floor1_y[ch][i];
        int highroom = range - pred;
        int lowroom = pred;
        int room = (highroom < lowroom ? highroom : lowroom) * 2;
        if (val != 0) {
            step2[lo] = true;
            step2[hi] = true;
            step2[i] = true;
            if (val >= room) {
                final_y[i] = (highroom > lowroom) ? (val - lowroom + pred) : (pred - val + highroom - 1);
            } else {
                final_y[i] = (val & 1) ? (pred - ((val + 1) >> 1)) : (pred + (val >> 1));
            }
        } else {
            step2[i] = false;
            final_y[i] = pred;
        }
    }

    int hx = 0;
    int hy = final_y[0] * f1->multiplier;
    for (uint8_t k = 1; k < f1->values; ++k) {
        uint8_t idx = f1->sorted_order[k];
        if (step2[idx]) {
            int lx = hx;
            int ly = hy;
            hx = f1->x_list[idx];
            hy = final_y[idx] * f1->multiplier;
            floor1_render_line(lx, ly, hx, hy, out, (int)n2);
        }
    }
    if (hx < (int)n2) {
        int yc = hy < 0 ? 0 : (hy > 255 ? 255 : hy);
        float mult = kFloor1InverseDbTable[yc];
        for (int x = hx; x < (int)n2; ++x) {
            out[x] *= mult;
        }
    }
}

static void decode_residue(
    lp_vorbis_state_t *st,
    const lp_residue_t *res,
    lp_bitreader_t *br,
    float **ch_vecs,
    bool *do_not_decode,
    int ch_count,
    uint32_t n2
) {
    uint32_t actual_size = (res->type == 2) ? (n2 * (uint32_t)ch_count) : n2;
    uint32_t r_begin = res->begin < actual_size ? res->begin : actual_size;
    uint32_t r_end = res->end < actual_size ? res->end : actual_size;
    if (r_end <= r_begin || res->partition_size == 0) return;

    uint32_t part_count = (r_end - r_begin) / res->partition_size;
    if (part_count == 0) return;

    const lp_codebook_t *classbook = &st->codebooks[res->classbook];
    if (!classbook->valid || classbook->dimensions == 0) return;
    uint32_t classwords = classbook->dimensions;

    int decode_ch_count = (res->type == 2) ? 1 : ch_count;
    uint32_t cls_stride = part_count + classwords;
    uint8_t *classifications = (uint8_t *)calloc((size_t)decode_ch_count * cls_stride, 1);
    if (!classifications) return;

    for (int pass = 0; pass < 8; ++pass) {
        uint32_t p = 0;
        while (p < part_count) {
            if (pass == 0) {
                for (int c = 0; c < decode_ch_count; ++c) {
                    if (res->type != 2 && do_not_decode[c]) continue;
                    int32_t temp = codebook_decode_scalar(classbook, br);
                    if (temp < 0) goto done;
                    uint32_t val = (uint32_t)temp;
                    for (int k = (int)classwords - 1; k >= 0; --k) {
                        classifications[(size_t)c * cls_stride + p + (uint32_t)k] =
                            (uint8_t)(val % res->classifications);
                        val /= res->classifications;
                    }
                }
            }
            for (uint32_t i = 0; i < classwords && p < part_count; ++i, ++p) {
                for (int c = 0; c < decode_ch_count; ++c) {
                    if (res->type != 2 && do_not_decode[c]) continue;
                    uint8_t vqclass = classifications[(size_t)c * cls_stride + p];
                    int16_t vqbook = res->books[vqclass][pass];
                    if (vqbook < 0) continue;
                    const lp_codebook_t *bk = &st->codebooks[vqbook];
                    if (!bk->valid || !bk->multiplicands || bk->dimensions == 0) continue;

                    uint32_t offset = r_begin + p * res->partition_size;
                    uint32_t dim = bk->dimensions;

                    if (res->type == 0) {
                        uint32_t step = res->partition_size / dim;
                        for (uint32_t s = 0; s < step; ++s) {
                            int32_t entry = codebook_decode_scalar(bk, br);
                            if (entry < 0) goto done;
                            const float *vec = bk->multiplicands + (size_t)entry * dim;
                            for (uint32_t d = 0; d < dim; ++d) {
                                uint32_t idx = offset + s + d * step;
                                if (idx < n2) ch_vecs[c][idx] += vec[d];
                            }
                        }
                    } else if (res->type == 1) {
                        uint32_t k = 0;
                        while (k < res->partition_size) {
                            int32_t entry = codebook_decode_scalar(bk, br);
                            if (entry < 0) goto done;
                            const float *vec = bk->multiplicands + (size_t)entry * dim;
                            for (uint32_t d = 0; d < dim && k < res->partition_size; ++d, ++k) {
                                uint32_t idx = offset + k;
                                if (idx < n2) ch_vecs[c][idx] += vec[d];
                            }
                        }
                    } else { /* res->type == 2 */
                        uint32_t k = 0;
                        while (k < res->partition_size) {
                            int32_t entry = codebook_decode_scalar(bk, br);
                            if (entry < 0) goto done;
                            const float *vec = bk->multiplicands + (size_t)entry * dim;
                            for (uint32_t d = 0; d < dim && k < res->partition_size; ++d, ++k) {
                                uint32_t flat = offset + k;
                                int target_ch = (int)(flat % (uint32_t)ch_count);
                                uint32_t target_idx = flat / (uint32_t)ch_count;
                                if (target_idx < n2) {
                                    ch_vecs[target_ch][target_idx] += vec[d];
                                }
                            }
                        }
                    }
                }
            }
        }
    }

done:
    free(classifications);
}

/*
 * Decodes one audio packet, performs IMDCT + overlap-add, and appends mono
 * samples (downmixed across channels) into `mono_out`.
 */
static bool decode_audio_packet(
    lp_vorbis_state_t *st,
    const uint8_t *pkt,
    size_t len,
    float **mono_out,
    size_t *mono_count,
    size_t *mono_cap,
    size_t hard_sample_limit
) {
    if (len == 0) return true;
    lp_bitreader_t br;
    br_init(&br, pkt, len);

    if (br_read_bit(&br) != 0) return true; /* Not an audio packet; skip */
    int mode_bits = ilog_u32(st->mode_count - 1);
    uint32_t mode_idx = br_read_bits(&br, mode_bits);
    if (br.eof || mode_idx >= st->mode_count) return false;

    const lp_mode_t *mode = &st->modes[mode_idx];
    uint32_t n = st->blocksize[mode->blockflag];
    uint32_t n2 = n >> 1;
    int prev_window_flag = 0;
    int next_window_flag = 0;
    if (mode->blockflag) {
        prev_window_flag = br_read_bit(&br);
        next_window_flag = br_read_bit(&br);
        if (br.eof) return false;
    }

    const lp_mapping_t *mp = &st->mappings[mode->mapping];

    /* 1. Floor decode */
    for (uint8_t ch = 0; ch < st->channels; ++ch) {
        memset(st->channel_buf[ch], 0, n * sizeof(float));
        uint8_t sm = mp->mux[ch];
        const lp_floor_t *fl = &st->floors[mp->submap_floor[sm]];
        if (fl->type == 1) {
            decode_floor1_channel(st, &fl->u.f1, &br, ch);
        } else {
            /* Floor 0 decode */
            const lp_floor0_t *f0 = &fl->u.f0;
            uint32_t amp = br_read_bits(&br, f0->amplitude_bits);
            if (amp == 0 || br.eof) {
                st->floor_nonzero[ch] = false;
            } else {
                int book_bits = ilog_u32(f0->number_of_books);
                uint32_t book_idx = br_read_bits(&br, book_bits);
                if (book_idx >= f0->number_of_books) {
                    st->floor_nonzero[ch] = false;
                } else {
                    st->floor_nonzero[ch] = true;
                    st->floor0_amp[ch] = (float)amp;
                    const lp_codebook_t *bk = &st->codebooks[f0->book_list[book_idx]];
                    float last = 0.0f;
                    uint8_t k = 0;
                    while (k < f0->order && bk->valid && bk->multiplicands && bk->dimensions > 0) {
                        int32_t entry = codebook_decode_scalar(bk, &br);
                        if (entry < 0) break;
                        const float *vec = bk->multiplicands + (size_t)entry * bk->dimensions;
                        for (uint32_t d = 0; d < bk->dimensions && k < f0->order; ++d, ++k) {
                            st->floor0_lsp[ch][k] = vec[d] + last;
                        }
                        if (k > 0) last = st->floor0_lsp[ch][k - 1];
                    }
                }
            }
        }
    }

    /* 2. Propagate nonzero across coupled channel pairs */
    bool no_residue[LP_MAX_CHANNELS];
    for (uint8_t ch = 0; ch < st->channels; ++ch) {
        no_residue[ch] = !st->floor_nonzero[ch];
    }
    for (uint16_t s = 0; s < mp->coupling_steps; ++s) {
        uint8_t m = mp->magnitude[s];
        uint8_t a = mp->angle[s];
        if (!no_residue[m] || !no_residue[a]) {
            no_residue[m] = false;
            no_residue[a] = false;
        }
    }

    /* 3. Residue decode per submap */
    for (uint8_t sm = 0; sm < mp->submaps; ++sm) {
        float *sub_vecs[LP_MAX_CHANNELS];
        bool sub_skip[LP_MAX_CHANNELS];
        int sub_ch = 0;
        for (uint8_t ch = 0; ch < st->channels; ++ch) {
            if (mp->mux[ch] == sm) {
                sub_vecs[sub_ch] = st->channel_buf[ch];
                sub_skip[sub_ch] = no_residue[ch];
                sub_ch++;
            }
        }
        if (sub_ch > 0) {
            bool any_active = false;
            for (int c = 0; c < sub_ch; ++c) {
                if (!sub_skip[c]) any_active = true;
            }
            if (any_active) {
                decode_residue(st, &st->residues[mp->submap_residue[sm]], &br, sub_vecs, sub_skip, sub_ch, n2);
            }
        }
    }

    /* 4. Inverse polar channel coupling */
    for (int s = (int)mp->coupling_steps - 1; s >= 0; --s) {
        float *mag = st->channel_buf[mp->magnitude[s]];
        float *ang = st->channel_buf[mp->angle[s]];
        for (uint32_t i = 0; i < n2; ++i) {
            float m = mag[i];
            float a = ang[i];
            if (m > 0.0f) {
                if (a > 0.0f) {
                    mag[i] = m;
                    ang[i] = m - a;
                } else {
                    ang[i] = m;
                    mag[i] = m + a;
                }
            } else {
                if (a > 0.0f) {
                    mag[i] = m;
                    ang[i] = m + a;
                } else {
                    ang[i] = m;
                    mag[i] = m - a;
                }
            }
        }
    }

    /* 5. Dot product with floor curve + IMDCT */
    for (uint8_t ch = 0; ch < st->channels; ++ch) {
        if (!st->floor_nonzero[ch]) {
            memset(st->channel_buf[ch], 0, n * sizeof(float));
            continue;
        }
        uint8_t sm = mp->mux[ch];
        const lp_floor_t *fl = &st->floors[mp->submap_floor[sm]];
        if (fl->type == 1) {
            apply_floor1_curve(st, &fl->u.f1, ch, st->channel_buf[ch], n2);
        } else {
            const lp_floor0_t *f0 = &fl->u.f0;
            float max_amp = (float)((1u << f0->amplitude_bits) - 1u);
            float scale = max_amp > 0.0f ? (st->floor0_amp[ch] / max_amp) * (float)f0->amplitude_offset : 0.0f;
            float gain = expf(0.11512925f * (scale - (float)f0->amplitude_offset));
            for (uint32_t i = 0; i < n2; ++i) {
                st->channel_buf[ch][i] *= gain;
            }
        }
        vorbis_imdct(st->channel_buf[ch], n, st->imdct_tmp);
    }

    /* 6. Windowing */
    uint32_t left_n = (mode->blockflag && !prev_window_flag) ? (st->blocksize[0] >> 1) : n2;
    uint32_t right_n = (mode->blockflag && !next_window_flag) ? (st->blocksize[0] >> 1) : n2;
    uint32_t left_start = (n2 - left_n) >> 1;
    uint32_t right_start = n2 + ((n2 - right_n) >> 1);
    uint32_t right_end = right_start + right_n;
    const float *left_win = st->window[(left_n == (st->blocksize[0] >> 1)) ? 0 : 1];
    const float *right_win = st->window[(right_n == (st->blocksize[0] >> 1)) ? 0 : 1];

    for (uint8_t ch = 0; ch < st->channels; ++ch) {
        float *b = st->channel_buf[ch];
        for (uint32_t i = 0; i < left_start; ++i) b[i] = 0.0f;
        for (uint32_t i = 0; i < left_n; ++i) b[left_start + i] *= left_win[i];
        for (uint32_t i = 0; i < right_n; ++i) b[right_start + i] *= right_win[right_n - 1 - i];
        for (uint32_t i = right_end; i < n; ++i) b[i] = 0.0f;
    }

    /* 7. Overlap-add with previous block and downmix to mono */
    if (st->has_prev_block) {
        uint32_t prev_n4 = st->prev_blocksize >> 2;
        uint32_t cur_n4 = n >> 2;
        uint32_t out_frames = prev_n4 + cur_n4;
        uint32_t overlap_n = (st->prev_blocksize < n) ? (st->prev_blocksize >> 1) : n2;
        uint32_t prev_offset = (st->prev_blocksize >> 1) - (prev_n4 + (overlap_n >> 1));
        uint32_t cur_offset = (n2 >> 1) - (overlap_n >> 1);
        float inv_ch = 1.0f / (float)st->channels;

        size_t emit_frames = out_frames;
        if (*mono_count + emit_frames > hard_sample_limit) {
            emit_frames = hard_sample_limit > *mono_count ? (hard_sample_limit - *mono_count) : 0;
        }
        if (emit_frames > 0) {
            if (*mono_count + emit_frames > *mono_cap) {
                size_t new_cap = *mono_cap ? (*mono_cap * 2) : 8192;
                while (new_cap < *mono_count + emit_frames) new_cap *= 2;
                if (new_cap > hard_sample_limit) new_cap = hard_sample_limit;
                float *grown = (float *)realloc(*mono_out, new_cap * sizeof(float));
                if (!grown) return false;
                *mono_out = grown;
                *mono_cap = new_cap;
            }
            for (size_t i = 0; i < emit_frames; ++i) {
                float sum = 0.0f;
                for (uint8_t ch = 0; ch < st->channels; ++ch) {
                    float s = 0.0f;
                    uint32_t p_idx = prev_offset + (uint32_t)i;
                    if (p_idx < (st->prev_blocksize >> 1)) {
                        s += st->prev_right[ch][p_idx];
                    }
                    if (i >= (size_t)(prev_n4 - (overlap_n >> 1))) {
                        uint32_t c_idx = cur_offset + (uint32_t)(i - (size_t)(prev_n4 - (overlap_n >> 1)));
                        if (c_idx < n2) {
                            s += st->channel_buf[ch][c_idx];
                        }
                    }
                    sum += s;
                }
                (*mono_out)[*mono_count + i] = sanitize_sample(sum * inv_ch);
            }
            *mono_count += emit_frames;
        }
    }

    /* Save right half for next overlap-add */
    for (uint8_t ch = 0; ch < st->channels; ++ch) {
        memcpy(st->prev_right[ch], st->channel_buf[ch] + n2, n2 * sizeof(float));
    }
    st->prev_blocksize = n;
    st->has_prev_block = true;
    return true;
}

/* ------------------------------------------------------------------------- */
/* Ogg Page Framing & Packet Reassembly (RFC 3533)                           */
/* ------------------------------------------------------------------------- */

typedef struct lp_ogg_reader {
    const uint8_t *data;
    size_t size;
    size_t pos;
    uint32_t serial;
    bool has_serial;
    uint8_t *pkt_buf;
    size_t pkt_len;
    size_t pkt_cap;
    const uint8_t *page_seg_table;
    const uint8_t *page_body;
    uint8_t page_seg_count;
    uint8_t page_seg_idx;
    size_t page_body_pos;
    size_t page_body_len;
} lp_ogg_reader_t;

static void ogg_free(lp_ogg_reader_t *r) {
    free(r->pkt_buf);
    memset(r, 0, sizeof(*r));
}

static bool ogg_next_page(lp_ogg_reader_t *r) {
    while (r->pos + 27 <= r->size) {
        if (memcmp(r->data + r->pos, "OggS", 4) != 0) {
            r->pos++;
            continue;
        }
        uint8_t version = r->data[r->pos + 4];
        if (version != 0) {
            r->pos++;
            continue;
        }
        uint32_t serial = read_le32(r->data + r->pos + 14);
        uint8_t seg_count = r->data[r->pos + 26];
        if (r->pos + 27 + seg_count > r->size) return false;
        const uint8_t *seg_table = r->data + r->pos + 27;
        size_t body_len = 0;
        for (uint8_t i = 0; i < seg_count; ++i) body_len += seg_table[i];
        if (r->pos + 27 + seg_count + body_len > r->size) return false;

        const uint8_t *body = seg_table + seg_count;
        r->pos += 27 + seg_count + body_len;

        if (!r->has_serial) {
            r->serial = serial;
            r->has_serial = true;
        } else if (serial != r->serial) {
            continue; /* Ignore multiplexed non-primary logical streams */
        }

        r->page_seg_table = seg_table;
        r->page_body = body;
        r->page_seg_count = seg_count;
        r->page_seg_idx = 0;
        r->page_body_pos = 0;
        r->page_body_len = body_len;
        return true;
    }
    return false;
}

static bool ogg_next_packet(lp_ogg_reader_t *r, const uint8_t **out_pkt, size_t *out_len) {
    r->pkt_len = 0;
    while (1) {
        if (r->page_seg_idx >= r->page_seg_count) {
            if (!ogg_next_page(r)) {
                if (r->pkt_len > 0) {
                    *out_pkt = r->pkt_buf;
                    *out_len = r->pkt_len;
                    return true;
                }
                return false;
            }
        }
        while (r->page_seg_idx < r->page_seg_count) {
            uint8_t lacing = r->page_seg_table[r->page_seg_idx++];
            if (r->page_body_pos + lacing > r->page_body_len) return false;
            if (r->pkt_len + lacing > r->pkt_cap) {
                size_t new_cap = r->pkt_cap ? (r->pkt_cap * 2) : 4096;
                while (new_cap < r->pkt_len + lacing) new_cap *= 2;
                if (new_cap > (16u * 1024u * 1024u)) return false;
                uint8_t *grown = (uint8_t *)realloc(r->pkt_buf, new_cap);
                if (!grown) return false;
                r->pkt_buf = grown;
                r->pkt_cap = new_cap;
            }
            if (lacing > 0) {
                memcpy(r->pkt_buf + r->pkt_len, r->page_body + r->page_body_pos, lacing);
                r->pkt_len += lacing;
                r->page_body_pos += lacing;
            }
            if (lacing < 255) {
                *out_pkt = r->pkt_buf;
                *out_len = r->pkt_len;
                return true;
            }
        }
    }
}

/* ------------------------------------------------------------------------- */
/* Public C API                                                              */
/* ------------------------------------------------------------------------- */

int32_t lp_vorbis_probe(const uint8_t *data, size_t size) {
    if (!data || size < 35) return 0;
    if (memcmp(data, "OggS", 4) != 0) return 0;
    uint8_t seg_count = data[26];
    size_t body_offset = 27u + (size_t)seg_count;
    if (body_offset + 7 > size) return 0;
    if (data[body_offset] == 1 && memcmp(data + body_offset + 1, "vorbis", 6) == 0) {
        return 1;
    }
    return 0;
}

lp_vorbis_decode_result_t lp_vorbis_decode_mono(
    const uint8_t *data,
    size_t size,
    int32_t target_sample_rate_hz,
    size_t max_output_samples
) {
    lp_vorbis_decode_result_t res;
    memset(&res, 0, sizeof(res));
    int32_t out_rate = (target_sample_rate_hz > 0) ? target_sample_rate_hz : LP_VORBIS_TARGET_SAMPLE_RATE;
    size_t out_cap = (max_output_samples > 0) ? max_output_samples : LP_VORBIS_MAX_MONO_SAMPLES;
    res.target_sample_rate_hz = out_rate;

    if (!data || size < 35) {
        res.status = LP_VORBIS_ERR_INVALID_ARG;
        return res;
    }
    if (memcmp(data, "OggS", 4) != 0) {
        res.status = LP_VORBIS_ERR_NOT_OGG;
        return res;
    }

    lp_ogg_reader_t ogg;
    memset(&ogg, 0, sizeof(ogg));
    ogg.data = data;
    ogg.size = size;

    lp_vorbis_state_t st;
    memset(&st, 0, sizeof(st));

    const uint8_t *pkt = NULL;
    size_t pkt_len = 0;

    /* Packet 1: Identification header */
    if (!ogg_next_packet(&ogg, &pkt, &pkt_len) || !parse_id_header(&st, pkt, pkt_len)) {
        res.status = LP_VORBIS_ERR_NOT_VORBIS;
        ogg_free(&ogg);
        state_free(&st);
        return res;
    }
    res.source_sample_rate_hz = (int32_t)st.sample_rate;
    res.source_channels = (int32_t)st.channels;

    /* Packet 2: Comment header */
    if (!ogg_next_packet(&ogg, &pkt, &pkt_len) || !parse_comment_header(pkt, pkt_len)) {
        res.status = LP_VORBIS_ERR_BAD_HEADER;
        ogg_free(&ogg);
        state_free(&st);
        return res;
    }

    /* Packet 3: Setup header */
    if (!ogg_next_packet(&ogg, &pkt, &pkt_len) || !parse_setup_header(&st, pkt, pkt_len)) {
        res.status = LP_VORBIS_ERR_BAD_HEADER;
        ogg_free(&ogg);
        state_free(&st);
        return res;
    }

    /* Compute source-rate sample limit with 1-sample margin to detect truncation accurately. */
    double ratio = (double)st.sample_rate / (double)out_rate;
    size_t source_limit = (size_t)ceil((double)out_cap * ratio) + 2;
    if (source_limit < out_cap + 2) source_limit = out_cap + 2;

    float *src_mono = NULL;
    size_t src_count = 0;
    size_t src_cap = 0;
    bool hit_limit = false;

    while (ogg_next_packet(&ogg, &pkt, &pkt_len)) {
        if (src_count >= source_limit) {
            hit_limit = true;
            break;
        }
        if (!decode_audio_packet(&st, pkt, pkt_len, &src_mono, &src_count, &src_cap, source_limit)) {
            free(src_mono);
            ogg_free(&ogg);
            state_free(&st);
            res.status = LP_VORBIS_ERR_CORRUPT_STREAM;
            return res;
        }
    }

    ogg_free(&ogg);
    state_free(&st);

    if (src_count == 0 || !src_mono) {
        free(src_mono);
        res.status = LP_VORBIS_ERR_EMPTY;
        return res;
    }

    /* Resample to target_sample_rate_hz if needed, enforcing out_cap. */
    if ((int32_t)res.source_sample_rate_hz == out_rate) {
        if (src_count > out_cap || hit_limit) {
            res.was_truncated = 1;
            if (src_count > out_cap) src_count = out_cap;
        }
        res.samples = src_mono;
        res.sample_count = src_count;
        res.status = LP_VORBIS_OK;
        return res;
    }

    double expected_out = (double)src_count * (double)out_rate / (double)res.source_sample_rate_hz;
    size_t out_count = (size_t)llround(expected_out);
    if (out_count == 0) out_count = 1;
    if (out_count > out_cap || hit_limit) {
        res.was_truncated = 1;
        if (out_count > out_cap) out_count = out_cap;
    }

    float *resampled = (float *)malloc(out_count * sizeof(float));
    if (!resampled) {
        free(src_mono);
        res.status = LP_VORBIS_ERR_OUT_OF_MEMORY;
        return res;
    }

    double step = (double)res.source_sample_rate_hz / (double)out_rate;
    for (size_t i = 0; i < out_count; ++i) {
        double src_pos = (double)i * step;
        size_t idx0 = (size_t)src_pos;
        if (idx0 >= src_count) idx0 = src_count - 1;
        size_t idx1 = (idx0 + 1 < src_count) ? (idx0 + 1) : idx0;
        float frac = (float)(src_pos - (double)idx0);
        float v = src_mono[idx0] + (src_mono[idx1] - src_mono[idx0]) * frac;
        resampled[i] = sanitize_sample(v);
    }

    free(src_mono);
    res.samples = resampled;
    res.sample_count = out_count;
    res.status = LP_VORBIS_OK;
    return res;
}

void lp_vorbis_free(float *samples) {
    free(samples);
}
