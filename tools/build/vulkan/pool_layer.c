// Test-only Vulkan layer for the single instance/device in pool_probe.gd.
// Reject allocation from the selected pool while the second request is active.
#include <vulkan/vk_layer.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static VkInstance instance;
static PFN_vkGetInstanceProcAddr next_instance;
static PFN_vkGetDeviceProcAddr next_device;
static PFN_vkAllocateDescriptorSets allocate_sets;
static VkDescriptorPool first_pool;

static VkResult allocate(VkDevice device, const VkDescriptorSetAllocateInfo *info, VkDescriptorSet *out) {
    const char *phase = getenv("HE_TEST_POOL_PHASE");
    if (phase && !strcmp(phase, "first")) first_pool = info->descriptorPool;
    if (phase && !strcmp(phase, "second") && info->descriptorPool == first_pool) {
        memset(out, 0, info->descriptorSetCount * sizeof(*out));
        fprintf(stderr, "POOL_PROBE injected\n");
        return VK_ERROR_FRAGMENTED_POOL;
    }
    return allocate_sets(device, info, out);
}

static VkResult create_instance(const VkInstanceCreateInfo *info, const VkAllocationCallbacks *alloc, VkInstance *out) {
    VkLayerInstanceCreateInfo *chain = (void *)info->pNext;
    while (chain && (chain->sType != VK_STRUCTURE_TYPE_LOADER_INSTANCE_CREATE_INFO || chain->function != VK_LAYER_LINK_INFO))
        chain = (void *)chain->pNext;
    if (!chain) return VK_ERROR_INITIALIZATION_FAILED;
    next_instance = chain->u.pLayerInfo->pfnNextGetInstanceProcAddr;
    chain->u.pLayerInfo = chain->u.pLayerInfo->pNext;
    PFN_vkCreateInstance create = (PFN_vkCreateInstance)next_instance(NULL, "vkCreateInstance");
    VkResult result = create(info, alloc, out);
    if (result == VK_SUCCESS) instance = *out;
    return result;
}

static VkResult create_device(VkPhysicalDevice gpu, const VkDeviceCreateInfo *info, const VkAllocationCallbacks *alloc, VkDevice *out) {
    VkLayerDeviceCreateInfo *chain = (void *)info->pNext;
    while (chain && (chain->sType != VK_STRUCTURE_TYPE_LOADER_DEVICE_CREATE_INFO || chain->function != VK_LAYER_LINK_INFO))
        chain = (void *)chain->pNext;
    if (!chain) return VK_ERROR_INITIALIZATION_FAILED;
    PFN_vkGetInstanceProcAddr lookup = chain->u.pLayerInfo->pfnNextGetInstanceProcAddr;
    next_device = chain->u.pLayerInfo->pfnNextGetDeviceProcAddr;
    chain->u.pLayerInfo = chain->u.pLayerInfo->pNext;
    PFN_vkCreateDevice create = (PFN_vkCreateDevice)lookup(instance, "vkCreateDevice");
    VkResult result = create(gpu, info, alloc, out);
    if (result == VK_SUCCESS)
        allocate_sets = (PFN_vkAllocateDescriptorSets)next_device(*out, "vkAllocateDescriptorSets");
    return result;
}

static PFN_vkVoidFunction device_proc(VkDevice device, const char *name) {
    if (!strcmp(name, "vkAllocateDescriptorSets")) return (PFN_vkVoidFunction)allocate;
    return next_device(device, name);
}

static PFN_vkVoidFunction instance_proc(VkInstance handle, const char *name) {
    if (!strcmp(name, "vkCreateInstance")) return (PFN_vkVoidFunction)create_instance;
    if (!strcmp(name, "vkCreateDevice")) return (PFN_vkVoidFunction)create_device;
    if (!strcmp(name, "vkGetDeviceProcAddr")) return (PFN_vkVoidFunction)device_proc;
    if (!strcmp(name, "vkAllocateDescriptorSets")) return (PFN_vkVoidFunction)allocate;
    return next_instance(handle, name);
}

VKAPI_ATTR VkResult VKAPI_CALL vkNegotiateLoaderLayerInterfaceVersion(VkNegotiateLayerInterface *api) {
    if (api->loaderLayerInterfaceVersion < 2) return VK_ERROR_INITIALIZATION_FAILED;
    api->loaderLayerInterfaceVersion = 2;
    api->pfnGetInstanceProcAddr = instance_proc;
    api->pfnGetDeviceProcAddr = device_proc;
    api->pfnGetPhysicalDeviceProcAddr = NULL;
    return VK_SUCCESS;
}
