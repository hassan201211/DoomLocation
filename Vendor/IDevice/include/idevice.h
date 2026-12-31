// Stub header matching jkcoxson/idevice ffi/idevice.h (cbindgen output).
// Overwritten automatically by CI after building idevice-ffi for aarch64-apple-ios.

#ifndef IDEVICE_H
#define IDEVICE_H

#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/types.h>
#include <sys/socket.h>

typedef socklen_t idevice_socklen_t;
typedef struct sockaddr idevice_sockaddr;

#define LOCKDOWN_PORT 62078

typedef enum IdeviceLogLevel {
    Disabled = 0,
    ErrorLevel = 1,
    Warn = 2,
    Info = 3,
    Debug = 4,
    Trace = 5,
} IdeviceLogLevel;

typedef enum IdeviceLoggerError {
    Success = 0,
    FileError = -1,
    AlreadyInitialized = -2,
    InvalidPathString = -3,
} IdeviceLoggerError;

typedef struct AdapterHandle AdapterHandle;
typedef struct CoreDeviceProxyHandle CoreDeviceProxyHandle;
typedef struct IdevicePairingFile IdevicePairingFile;
typedef struct IdeviceProviderHandle IdeviceProviderHandle;
typedef struct LocationSimulationHandle LocationSimulationHandle;
typedef struct LocationSimulationServiceHandle LocationSimulationServiceHandle;
typedef struct ReadWriteOpaque ReadWriteOpaque;
typedef struct RemoteServerHandle RemoteServerHandle;
typedef struct RsdHandshakeHandle RsdHandshakeHandle;

typedef struct IdeviceFfiError {
    int32_t code;
    int32_t sub_code;
    const char *message;
} IdeviceFfiError;

enum IdeviceLoggerError idevice_init_logger(enum IdeviceLogLevel console_level,
                                            enum IdeviceLogLevel file_level,
                                            char *file_path);

void idevice_error_free(struct IdeviceFfiError *err);

struct IdeviceFfiError *idevice_pairing_file_read(const char *path,
                                                  struct IdevicePairingFile **pairing_file);

struct IdeviceFfiError *idevice_pairing_file_from_bytes(const uint8_t *data,
                                                        uintptr_t size,
                                                        struct IdevicePairingFile **pairing_file);

void idevice_pairing_file_free(struct IdevicePairingFile *pairing_file);

struct IdeviceFfiError *idevice_tcp_provider_new(const idevice_sockaddr *ip,
                                                 struct IdevicePairingFile *pairing_file,
                                                 const char *label,
                                                 struct IdeviceProviderHandle **provider);

void idevice_provider_free(struct IdeviceProviderHandle *provider);

struct IdeviceFfiError *core_device_proxy_connect(struct IdeviceProviderHandle *provider,
                                                  struct CoreDeviceProxyHandle **client);

struct IdeviceFfiError *core_device_proxy_get_server_rsd_port(struct CoreDeviceProxyHandle *handle,
                                                              uint16_t *port);

struct IdeviceFfiError *core_device_proxy_create_tcp_adapter(struct CoreDeviceProxyHandle *handle,
                                                             struct AdapterHandle **adapter);

void core_device_proxy_free(struct CoreDeviceProxyHandle *handle);

struct IdeviceFfiError *adapter_connect(struct AdapterHandle *adapter_handle,
                                        uint16_t port,
                                        struct ReadWriteOpaque **stream_handle);

struct IdeviceFfiError *adapter_close(struct AdapterHandle *handle);

void adapter_free(struct AdapterHandle *handle);

struct IdeviceFfiError *rsd_handshake_new(struct ReadWriteOpaque *socket,
                                          struct RsdHandshakeHandle **handle);

void rsd_handshake_free(struct RsdHandshakeHandle *handle);

struct IdeviceFfiError *remote_server_connect_rsd(struct AdapterHandle *provider,
                                                  struct RsdHandshakeHandle *handshake,
                                                  struct RemoteServerHandle **handle);

void remote_server_free(struct RemoteServerHandle *handle);

struct IdeviceFfiError *location_simulation_new(struct RemoteServerHandle *server,
                                                struct LocationSimulationHandle **handle);

struct IdeviceFfiError *location_simulation_set(struct LocationSimulationHandle *handle,
                                                double latitude,
                                                double longitude);

struct IdeviceFfiError *location_simulation_clear(struct LocationSimulationHandle *handle);

typedef struct PairableHostCancel PairableHostCancel;
typedef struct PairableHostHandle PairableHostHandle;
typedef struct RpPairingFileHandle RpPairingFileHandle;
typedef struct RpPairingPeerDeviceC RpPairingPeerDeviceC;

void location_simulation_free(struct LocationSimulationHandle *handle);
void idevice_string_free(char *string);
void idevice_data_free(uint8_t *data, uintptr_t len);

struct IdeviceFfiError *pairable_host_prepare(
    const char *name,
    const char *model,
    bool allows_pinless_pairing,
    struct PairableHostHandle **out_handle,
    char **out_service_id,
    uint8_t **out_txt_data,
    uintptr_t *out_txt_len,
    uint8_t *out_host_alt_irk
);

struct IdeviceFfiError *pairable_host_accept_fd(
    struct PairableHostHandle *handle,
    int32_t fd,
    void (*pin_cb)(const char *pin, void *context),
    void *ctx,
    struct RpPairingPeerDeviceC **out_peer_device,
    struct RpPairingFileHandle **out_pairing_file
);

void pairable_host_free(struct PairableHostHandle *handle);

struct PairableHostCancel *pairable_host_cancel_new(void);
void pairable_host_cancel_signal(const struct PairableHostCancel *cancel);
void pairable_host_cancel_free(struct PairableHostCancel *cancel);

struct IdeviceFfiError *pairable_host_accept(
    const char *name,
    const char *model,
    uint16_t port,
    void (*pin_callback)(const char *pin, void *context),
    void *pin_context,
    const struct PairableHostCancel *cancel,
    uint8_t *out_host_alt_irk,
    struct RpPairingPeerDeviceC **out_peer_device,
    struct RpPairingFileHandle **out_pairing_file
);

struct IdeviceFfiError *rp_pairing_file_read(const char *path,
                                             struct RpPairingFileHandle **out);
struct IdeviceFfiError *rp_pairing_file_write(struct RpPairingFileHandle *handle, const char *path);
void rp_pairing_file_free(struct RpPairingFileHandle *handle);

struct IdeviceFfiError *tunnel_create_rppairing(
    const idevice_sockaddr *addr,
    idevice_socklen_t addr_len,
    const char *hostname,
    struct RpPairingFileHandle *pairing_file,
    const char *(*pin_callback)(void *context),
    void *pin_context,
    struct AdapterHandle **out_adapter,
    struct RsdHandshakeHandle **out_handshake
);

#endif /* IDEVICE_H */
