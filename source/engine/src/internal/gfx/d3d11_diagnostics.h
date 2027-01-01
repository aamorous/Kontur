/* Error-only diagnostics; adapter metadata is captured once at startup. */
static const char *kp_hresult_name(HRESULT result) {
    if (result == DXGI_ERROR_DEVICE_REMOVED)
        return "DXGI_ERROR_DEVICE_REMOVED";
    if (result == DXGI_ERROR_DEVICE_HUNG)
        return "DXGI_ERROR_DEVICE_HUNG";
    if (result == DXGI_ERROR_DEVICE_RESET)
        return "DXGI_ERROR_DEVICE_RESET";
    if (result == DXGI_ERROR_DRIVER_INTERNAL_ERROR)
        return "DXGI_ERROR_DRIVER_INTERNAL_ERROR";
    if (result == DXGI_ERROR_INVALID_CALL)
        return "DXGI_ERROR_INVALID_CALL";
    if (result == DXGI_ERROR_UNSUPPORTED)
        return "DXGI_ERROR_UNSUPPORTED";
    if (result == DXGI_ERROR_SDK_COMPONENT_MISSING)
        return "DXGI_ERROR_SDK_COMPONENT_MISSING";
    if (result == E_INVALIDARG)
        return "E_INVALIDARG";
    if (result == E_OUTOFMEMORY)
        return "E_OUTOFMEMORY";
    if (result == E_FAIL)
        return "E_FAIL";
    if (result == S_OK)
        return "S_OK";
    return "HRESULT";
}

static void kp_adapter_info(kp_device *v) {
    IDXGIDevice *device = NULL;
    IDXGIAdapter *adapter = NULL;
    DXGI_ADAPTER_DESC desc = {0};
    if (SUCCEEDED(ID3D11Device_QueryInterface(v->device, &IID_IDXGIDevice, (void **)&device)) &&
        SUCCEEDED(IDXGIDevice_GetAdapter(device, &adapter)) &&
        SUCCEEDED(IDXGIAdapter_GetDesc(adapter, &desc))) {
        v->vendor_id = desc.VendorId;
        v->device_id = desc.DeviceId;
        if (!WideCharToMultiByte(CP_UTF8, 0, desc.Description, -1, v->adapter, sizeof v->adapter, NULL, NULL))
            snprintf(v->adapter, sizeof v->adapter, "DXGI adapter");
    }
    KP_RELEASE(adapter);
    KP_RELEASE(device);
}

static void kp_debug_messages(kp_device *v) {
    if (!v->debug)
        return;
    UINT64 count = ID3D11InfoQueue_GetNumStoredMessagesAllowedByRetrievalFilter(v->debug);
    UINT64 first = count > 16 ? count - 16 : 0;
    for (UINT64 i = first; i < count; i++) {
        SIZE_T bytes = 0;
        if (FAILED(ID3D11InfoQueue_GetMessage(v->debug, i, NULL, &bytes)) || bytes < sizeof(D3D11_MESSAGE) || bytes > 65536)
            continue;
        D3D11_MESSAGE *message = malloc(bytes);
        if (!message)
            break;
        if (SUCCEEDED(ID3D11InfoQueue_GetMessage(v->debug, i, message, &bytes)) &&
            message->Severity <= D3D11_MESSAGE_SEVERITY_WARNING && message->pDescription)
            fprintf(stderr, "D3D11 debug %u: %s\n", (unsigned)message->ID, message->pDescription);
        free(message);
    }
    ID3D11InfoQueue_ClearStoredMessages(v->debug);
}

static int kp_result(kp_device *v, HRESULT result, const char *operation) {
    if (SUCCEEDED(result))
        return 1;
    int lost = result == DXGI_ERROR_DEVICE_REMOVED || result == DXGI_ERROR_DEVICE_HUNG ||
               result == DXGI_ERROR_DEVICE_RESET || result == DXGI_ERROR_DRIVER_INTERNAL_ERROR;
    HRESULT reason = lost && v->device ? ID3D11Device_GetDeviceRemovedReason(v->device) : result;
    if (lost)
        v->cpu->lost = 1;
    char error[896];
    snprintf(error, sizeof error, "%s (D3D11 %s 0x%08lx; GPU=%s, vendor=0x%04x, device=0x%04x, FL=0x%04x; %s%s 0x%08lx)",
             operation, kp_hresult_name(result), (unsigned long)result,
             v->adapter[0] ? v->adapter : "unknown", v->vendor_id, v->device_id, (unsigned)v->feature_level,
             lost ? "removal=" : "result=", kp_hresult_name(reason), (unsigned long)reason);
    kp_debug_messages(v);
    return kg_fail(v->cpu, error);
}
