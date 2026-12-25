#include <stddef.h>
#include <string.h>
#include <stdlib.h>

typedef struct {
    const char *data;
    size_t len;
} llvm_string_ref;

/* Override llvm::sys::getHostCPUName() -> "generic" (ARMv8 NEON, no SVE/SVE2) */
llvm_string_ref _ZN4llvm3sys14getHostCPUNameEv(void) {
    static const char cpu[] = "generic";
    llvm_string_ref r = { cpu, sizeof(cpu) - 1 };
    return r;
}

/* Override C API LLVMGetHostCPUName() just in case */
char *LLVMGetHostCPUName(void) {
    return strdup("generic");
}
