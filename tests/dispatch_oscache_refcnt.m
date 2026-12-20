// Guest-only test (needs a real dyld shared cache that holds OS_object subclasses; on a host without one it reports
// that and passes). Run through tests/darling/run-single.sh like the other dispatch_test_* binaries.
//
// _os_objc_alloc (src/object.m) starts the counts of an OS_object whose class lies in the shared cache at 1/1 instead of
// the zeroed 0/0 every other class gets. Counts here are 0-based: -retainCount is xref_cnt + 1 (src/object.c:27-33) and
// the last release is the one that takes xref_cnt to -1 (src/object.c:104-110). This test allocates one instance of
// each cache class that derives from OS_object and checks the contract a fresh object has: retainCount 1, and
// retain then release leaves it at 1. A class that starts at 1/1 reports 2 and needs two releases to die, which is a
// leak; the test is written to fail on that. Whether cache classes need 1/1 for some other reason is NOT established
// by this test: it records what the allocator does, and the guest run decides.
#include <objc/runtime.h>
#include <os/object_private.h>
#include <stdlib.h>
#include <string.h>
#include <bsdtests.h>

#include "dispatch_test.h"

extern const void *_dyld_get_shared_cache_range(size_t *length);

static int
derives_from_os_object(Class cls)
{
	for (Class c = class_getSuperclass(cls); c; c = class_getSuperclass(c)) {
		if (strcmp(class_getName(c), "OS_object") == 0) return 1;
	}
	return 0;
}

int
main(void)
{
	dispatch_test_start("OS_object classes from the shared cache start with a 1-based retain count");

	size_t cache_len = 0;
	const char *cache = _dyld_get_shared_cache_range(&cache_len);
	if (!cache) {
		test_skip("no dyld shared cache in this process");
		test_stop();
	}

	unsigned count = 0, checked = 0;
	Class *classes = objc_copyClassList(&count);
	for (unsigned i = 0; i < count; i++) {
		const char *p = (const char *)classes[i];
		if (p < cache || (size_t)(p - cache) >= cache_len) continue;
		if (!derives_from_os_object(classes[i])) continue;
		id obj = _os_object_alloc_realized(classes[i], sizeof(void *) + 2 * sizeof(int));
		test_ptr_notnull("allocated an instance", obj);
		if (!obj) continue;
		test_long(class_getName(classes[i]), (long)[obj retainCount], 1);
		[obj retain];
		[obj release];
		test_long("retain then release", (long)[obj retainCount], 1);
		[obj release]; // the one release a fresh object owes
		checked++;
	}
	free(classes);
	if (!checked) test_skip("no OS_object subclass lives in the shared cache");
	test_stop();
	return 0;
}
