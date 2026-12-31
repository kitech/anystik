#include "avif_cache.h"

#include <string.h>

#ifdef HAVE_LIBHEIF
#include <libheif/heif.h>
#endif

bool avifCacheAvailable()
{
#ifdef HAVE_LIBHEIF
    return true;
#else
    return false;
#endif
}

bool avifLooksLike(const void* data, size_t len)
{
    const uint8_t* p = (const uint8_t*)data;
    if (!p || len < 12) {
        return false;
    }
    if (!(p[4] == 'f' && p[5] == 't' && p[6] == 'y' && p[7] == 'p')) {
        return false;
    }
    if (p[8] == 'a' && p[9] == 'v' && p[10] == 'i' && (p[11] == 'f' || p[11] == 's')) {
        return true;
    }
    if (len >= 16 && p[12] == 'a' && p[13] == 'v' && p[14] == 'i' && (p[15] == 'f' || p[15] == 's')) {
        return true;
    }
    return false;
}

bool avifEncodeRgba(const uint8_t* rgba, int width, int height, int rowBytes,
                    std::vector<uint8_t>* out, int quality)
{
    if (out) {
        out->clear();
    }
#ifndef HAVE_LIBHEIF
    (void)rgba;
    (void)width;
    (void)height;
    (void)rowBytes;
    (void)quality;
    return false;
#else
    if (!rgba || !out || width <= 0 || height <= 0 || rowBytes < width * 4) {
        return false;
    }

    struct heif_context* ctx = heif_context_alloc();
    if (!ctx) {
        return false;
    }

    struct heif_image* image = NULL;
    struct heif_error err = heif_image_create(width, height, heif_colorspace_RGB,
                                              heif_chroma_interleaved_RGBA, &image);
    if (err.code != heif_error_Ok || !image) {
        heif_context_free(ctx);
        return false;
    }

    err = heif_image_add_plane(image, heif_channel_interleaved, width, height, 32);
    if (err.code != heif_error_Ok) {
        heif_image_release(image);
        heif_context_free(ctx);
        return false;
    }

    int stride = 0;
    uint8_t* plane = heif_image_get_plane(image, heif_channel_interleaved, &stride);
    if (!plane || stride < width * 4) {
        heif_image_release(image);
        heif_context_free(ctx);
        return false;
    }
    for (int y = 0; y < height; ++y) {
        memcpy(plane + (size_t)y * (size_t)stride, rgba + (size_t)y * (size_t)rowBytes, (size_t)width * 4);
    }

    struct heif_encoder* encoder = NULL;
    err = heif_context_get_encoder_for_format(ctx, heif_compression_AV1, &encoder);
    if (err.code != heif_error_Ok || !encoder) {
        heif_image_release(image);
        heif_context_free(ctx);
        return false;
    }
    if (quality < 0) { quality = 0; }
    if (quality > 100) { quality = 100; }
    heif_encoder_set_lossy_quality(encoder, quality);

    struct heif_image_handle* handle = NULL;
    err = heif_context_encode_image(ctx, image, encoder, NULL, &handle);
    heif_encoder_release(encoder);
    if (err.code != heif_error_Ok || !handle) {
        heif_image_release(image);
        heif_context_free(ctx);
        return false;
    }

    struct heif_writer writer;
    memset(&writer, 0, sizeof(writer));
    writer.writer_api_version = 1;
    writer.write = [](struct heif_context*, const void* data, size_t size, void* userdata) -> struct heif_error {
        std::vector<uint8_t>* v = (std::vector<uint8_t>*)userdata;
        const uint8_t* bytes = (const uint8_t*)data;
        if (!v || (!bytes && size > 0)) {
            struct heif_error e = { heif_error_Usage_error, heif_suberror_Null_pointer_argument, "bad write" };
            return e;
        }
        v->insert(v->end(), bytes, bytes + size);
        struct heif_error ok = { heif_error_Ok, heif_suberror_Unspecified, "ok" };
        return ok;
    };

    err = heif_context_write(ctx, &writer, out);
    heif_image_handle_release(handle);
    heif_image_release(image);
    heif_context_free(ctx);
    if (err.code != heif_error_Ok || out->empty()) {
        out->clear();
        return false;
    }
    return true;
#endif
}

bool avifDecodeToRgba(const void* data, size_t len,
                      std::vector<uint8_t>* outRgba, int* width, int* height)
{
    if (outRgba) {
        outRgba->clear();
    }
    if (width) { *width = 0; }
    if (height) { *height = 0; }
#ifndef HAVE_LIBHEIF
    (void)data;
    (void)len;
    return false;
#else
    if (!data || len == 0 || !outRgba) {
        return false;
    }

    struct heif_context* ctx = heif_context_alloc();
    if (!ctx) {
        return false;
    }
    struct heif_error err = heif_context_read_from_memory_without_copy(ctx, data, len, NULL);
    if (err.code != heif_error_Ok) {
        heif_context_free(ctx);
        return false;
    }

    struct heif_image_handle* handle = NULL;
    err = heif_context_get_primary_image_handle(ctx, &handle);
    if (err.code != heif_error_Ok || !handle) {
        heif_context_free(ctx);
        return false;
    }

    struct heif_image* image = NULL;
    err = heif_decode_image(handle, &image, heif_colorspace_RGB, heif_chroma_interleaved_RGBA, NULL);
    if (err.code != heif_error_Ok || !image) {
        heif_image_handle_release(handle);
        heif_context_free(ctx);
        return false;
    }

    int w = heif_image_get_width(image, heif_channel_interleaved);
    int h = heif_image_get_height(image, heif_channel_interleaved);
    int stride = 0;
    const uint8_t* plane = heif_image_get_plane_readonly(image, heif_channel_interleaved, &stride);
    if (!plane || w <= 0 || h <= 0 || stride < w * 4) {
        heif_image_release(image);
        heif_image_handle_release(handle);
        heif_context_free(ctx);
        return false;
    }

    outRgba->resize((size_t)w * (size_t)h * 4);
    for (int y = 0; y < h; ++y) {
        memcpy(&(*outRgba)[(size_t)y * (size_t)w * 4], plane + (size_t)y * (size_t)stride, (size_t)w * 4);
    }
    if (width) { *width = w; }
    if (height) { *height = h; }

    heif_image_release(image);
    heif_image_handle_release(handle);
    heif_context_free(ctx);
    return true;
#endif
}
