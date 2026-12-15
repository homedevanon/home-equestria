# Vulkan descriptor pool recovery for the 4.5 export template

Use this backport when building a custom Home: Equestria template based on
Godot 4.5-stable (876b29033). Godot 4.5.2 already includes both changes.
Rebuild and ship the executable to deliver the fix. A game pack update alone
cannot change the Vulkan allocator.

During a Linux OpenXR save load, the renderer repeatedly reported
`Cannot allocate descriptor sets, error -12` before a null uniform set bind.
The first allocation failed while residents were still spawning. A particular
resident or save is unnecessary to exercise this path.

The patch combines two Godot 4.5 maintenance commits, with their license and
commit IDs in the header.

* [Retry pool allocation](https://github.com/godotengine/godot/commit/f767a389610771d9168db7b42241675f74ce8faf)
  when an existing pool reports fragmentation or exhaustion. Try the other
  pools, then one new pool. Count the set only after allocation succeeds.
* [Count immutable samplers](https://github.com/godotengine/godot/commit/6c2d9c871139df1d437925df9e720b2e4ab47a37)
  in pool sizing even though they require no descriptor write.

## Apply to the engine

From the game checkout, set `GODOT_SRC` to the custom engine checkout.
Apply once before the usual template build, retaining the existing HE changes
and build options.

```sh
patch_file="$PWD/tools/build/vulkan/godot-4.5-descriptor-pools.patch"
git -C "$GODOT_SRC" apply --check "$patch_file" &&
    git -C "$GODOT_SRC" apply "$patch_file"
```

## Verify the Linux template

Use a Linux x86_64 graphical session with Vulkan, a C compiler, Vulkan
development headers and GNU coreutils. Pass the executable to the test.

```sh
tools/build/vulkan/test_pool_recovery.sh "$TEMPLATE"
```

The test copies the executable into an empty project and enables a temporary
Vulkan layer only for that process. It creates one storage-buffer uniform
set, then makes the same pool return `VK_ERROR_FRAGMENTED_POOL` during the
second allocation. Both sets must remain valid. The test fails if the layer
never intervened. It never binds an invalid set or dispatches compute work.

The original template should report `POOL_PROBE recovered=false` and fail.
The rebuilt template should print `POOL_PROBE injected` and
`POOL_PROBE recovered=true` and exit successfully. Also test Continue with a
disposable copy of a populated world in OpenXR, through loading, several
seconds of play and shutdown. Check the log for descriptor and bind errors.
