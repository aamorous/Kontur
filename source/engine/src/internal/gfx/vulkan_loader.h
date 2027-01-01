/* Vulkan is optional in combined bundles; direct builds keep prototypes. */
#include <dlfcn.h>
#include <stdio.h>
#define KV_VULKAN_FUNCTIONS(X)                   \
    X(vkAcquireNextImageKHR)                     \
    X(vkAllocateCommandBuffers)                  \
    X(vkAllocateDescriptorSets)                  \
    X(vkAllocateMemory)                          \
    X(vkBeginCommandBuffer)                      \
    X(vkBindBufferMemory)                        \
    X(vkBindImageMemory)                         \
    X(vkCmdBeginRenderPass)                      \
    X(vkCmdBindDescriptorSets)                   \
    X(vkCmdBindIndexBuffer)                      \
    X(vkCmdBindPipeline)                         \
    X(vkCmdBindVertexBuffers)                    \
    X(vkCmdBlitImage)                            \
    X(vkCmdClearColorImage)                      \
    X(vkCmdClearDepthStencilImage)               \
    X(vkCmdCopyBufferToImage)                    \
    X(vkCmdCopyImageToBuffer)                    \
    X(vkCmdDraw)                                 \
    X(vkCmdDrawIndexed)                          \
    X(vkCmdDrawIndexedIndirect)                  \
    X(vkCmdDispatch)                             \
    X(vkCmdEndRenderPass)                        \
    X(vkCmdPipelineBarrier)                      \
    X(vkCmdResetQueryPool)                       \
    X(vkCmdSetScissor)                           \
    X(vkCmdSetViewport)                          \
    X(vkCmdWriteTimestamp)                       \
    X(vkCreateBuffer)                            \
    X(vkCreateCommandPool)                       \
    X(vkCreateDescriptorPool)                    \
    X(vkCreateDescriptorSetLayout)               \
    X(vkCreateDevice)                            \
    X(vkCreateFence)                             \
    X(vkCreateFramebuffer)                       \
    X(vkCreateGraphicsPipelines)                 \
    X(vkCreateComputePipelines)                  \
    X(vkCreateImage)                             \
    X(vkCreateImageView)                         \
    X(vkCreateInstance)                          \
    X(vkCreatePipelineCache)                     \
    X(vkCreatePipelineLayout)                    \
    X(vkCreateQueryPool)                         \
    X(vkCreateRenderPass)                        \
    X(vkCreateSampler)                           \
    X(vkCreateSemaphore)                         \
    X(vkCreateShaderModule)                      \
    X(vkCreateSwapchainKHR)                      \
    X(vkDestroyBuffer)                           \
    X(vkDestroyCommandPool)                      \
    X(vkDestroyDescriptorPool)                   \
    X(vkDestroyDescriptorSetLayout)              \
    X(vkDestroyDevice)                           \
    X(vkDestroyFence)                            \
    X(vkDestroyFramebuffer)                      \
    X(vkDestroyImage)                            \
    X(vkDestroyImageView)                        \
    X(vkDestroyInstance)                         \
    X(vkDestroyPipeline)                         \
    X(vkDestroyPipelineCache)                    \
    X(vkDestroyPipelineLayout)                   \
    X(vkDestroyQueryPool)                        \
    X(vkDestroyRenderPass)                       \
    X(vkDestroySampler)                          \
    X(vkDestroySemaphore)                        \
    X(vkDestroyShaderModule)                     \
    X(vkDestroySurfaceKHR)                       \
    X(vkDestroySwapchainKHR)                     \
    X(vkDeviceWaitIdle)                          \
    X(vkEndCommandBuffer)                        \
    X(vkEnumeratePhysicalDevices)                \
    X(vkFlushMappedMemoryRanges)                 \
    X(vkFreeCommandBuffers)                      \
    X(vkFreeMemory)                              \
    X(vkGetBufferMemoryRequirements)             \
    X(vkGetDeviceQueue)                          \
    X(vkGetFenceStatus)                          \
    X(vkGetImageMemoryRequirements)              \
    X(vkGetInstanceProcAddr)                     \
    X(vkGetPhysicalDeviceFeatures)               \
    X(vkGetPhysicalDeviceFormatProperties)       \
    X(vkGetPhysicalDeviceImageFormatProperties)  \
    X(vkGetPhysicalDeviceMemoryProperties)       \
    X(vkGetPhysicalDeviceProperties)             \
    X(vkGetPhysicalDeviceQueueFamilyProperties)  \
    X(vkGetPhysicalDeviceSurfaceCapabilitiesKHR) \
    X(vkGetPhysicalDeviceSurfaceFormatsKHR)      \
    X(vkGetPhysicalDeviceSurfaceSupportKHR)      \
    X(vkGetQueryPoolResults)                     \
    X(vkGetSwapchainImagesKHR)                   \
    X(vkInvalidateMappedMemoryRanges)            \
    X(vkMapMemory)                               \
    X(vkQueuePresentKHR)                         \
    X(vkQueueSubmit)                             \
    X(vkGetPipelineCacheData)                    \
    X(vkResetCommandPool)                        \
    X(vkResetDescriptorPool)                     \
    X(vkResetFences)                             \
    X(vkUnmapMemory)                             \
    X(vkUpdateDescriptorSets)                    \
    X(vkWaitForFences)
#if defined(__ANDROID__)
#define KV_VULKAN_SURFACE(X) X(vkCreateAndroidSurfaceKHR)
#else
#define KV_VULKAN_SURFACE(X) X(vkCreateXlibSurfaceKHR)
#endif
#define KV_DECLARE(name) static PFN_##name name;
KV_VULKAN_FUNCTIONS(KV_DECLARE)
KV_VULKAN_SURFACE(KV_DECLARE)
#undef KV_DECLARE

static const char *kv_load_vulkan(void) {
    static void *module;
    static int ready;
    static char error[192];
    if (ready)
        return NULL;
#if defined(__ANDROID__)
    const char *library = "libvulkan.so";
#else
    const char *library = "libvulkan.so.1";
#endif
    module = dlopen(library, RTLD_NOW | RTLD_LOCAL);
    if (!module) {
        snprintf(error, sizeof error, "Vulkan loader unavailable (%s)", library);
        return error;
    }
#define KV_LOAD(name)                                                         \
    do {                                                                      \
        name = (PFN_##name)dlsym(module, #name);                              \
        if (!name) {                                                          \
            snprintf(error, sizeof error, "Vulkan loader missing %s", #name); \
            dlclose(module);                                                  \
            module = NULL;                                                    \
            return error;                                                     \
        }                                                                     \
    } while (0);
    KV_VULKAN_FUNCTIONS(KV_LOAD)
    KV_VULKAN_SURFACE(KV_LOAD)
#undef KV_LOAD
    /* Keep function pointers valid across devices and fallback attempts. */
    ready = 1;
    return NULL;
}

#undef KV_VULKAN_FUNCTIONS
#undef KV_VULKAN_SURFACE
