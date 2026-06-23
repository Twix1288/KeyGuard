#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <mach/mach.h>
#include <dlfcn.h>
#include <sys/mman.h>
#include <mach/mach_vm.h>

// A simple red team test script to simulate dylib injection via task_for_pid
// It maps an executable memory region in the target process.

int main(int argc, char *argv[]) {
    if (argc < 2) {
        printf("Usage: %s <pid>\n", argv[0]);
        return 1;
    }
    
    pid_t target_pid = atoi(argv[1]);
    mach_port_t task;
    
    kern_return_t kr = task_for_pid(mach_task_self(), target_pid, &task);
    if (kr != KERN_SUCCESS) {
        printf("Failed to get task_for_pid. (Requires root and entitlements)\n");
        return 1;
    }
    
    printf("Successfully acquired task port for PID %d\n", target_pid);
    
    // Allocate executable memory in the remote task (simulating dylib load)
    mach_vm_address_t remote_addr = 0;
    mach_vm_size_t size = 4096;
    
    kr = mach_vm_allocate(task, &remote_addr, size, VM_FLAGS_ANYWHERE);
    if (kr != KERN_SUCCESS) {
        printf("Failed to allocate remote memory.\n");
        return 1;
    }
    
    // Change protection to PROT_EXEC to trigger ES_EVENT_TYPE_NOTIFY_MMAP audit
    kr = mach_vm_protect(task, remote_addr, size, FALSE, VM_PROT_READ | VM_PROT_EXECUTE);
    if (kr != KERN_SUCCESS) {
        printf("Failed to set PROT_EXEC on remote memory.\n");
        return 1;
    }
    
    printf("Successfully mapped PROT_EXEC memory at 0x%llx in target PID.\n", remote_addr);
    printf("The KeyGuard Agent should have detected this MMAP and neutralized the process.\n");
    
    return 0;
}
