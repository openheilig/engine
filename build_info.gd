## Build provenance. tools/android_build_sideload.sh regenerates this file in the
## staging project at export time, stamped with the commit the APK was built from;
## the committed default is what an un-stamped source tree (dev run) shows.
const GIT_COMMIT := "dev"


static func git_commit() -> String:
	return GIT_COMMIT