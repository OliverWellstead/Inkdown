#ifndef INKDOWN_BACKEND_H
#define INKDOWN_BACKEND_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Runs one JSON request against the Rust vault backend and returns a
/// heap-allocated JSON response. The caller owns the response and must release
/// it with `inkdown_backend_free`.
char *inkdown_backend_call(const char *request);

/// Stores image bytes in the vault's images folder. Returns the same JSON
/// envelope as `inkdown_backend_call`.
char *inkdown_backend_store_image(
    const char *vault,
    const char *file_extension,
    double timestamp,
    const uint8_t *bytes,
    size_t length
);

/// Releases a response returned by the backend.
void inkdown_backend_free(char *value);

#ifdef __cplusplus
}
#endif

#endif
