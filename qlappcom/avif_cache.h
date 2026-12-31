#pragma once

#include <stddef.h>
#include <stdint.h>
#include <vector>

bool avifCacheAvailable();
bool avifLooksLike(const void* data, size_t len);

/* RGBA8 -> AVIF bytes. Returns false on failure or when libheif is unavailable. */
bool avifEncodeRgba(const uint8_t* rgba, int width, int height, int rowBytes,
                    std::vector<uint8_t>* out, int quality);

/* AVIF bytes -> RGBA8. Returns false on failure or when libheif is unavailable. */
bool avifDecodeToRgba(const void* data, size_t len,
                      std::vector<uint8_t>* outRgba, int* width, int* height);
