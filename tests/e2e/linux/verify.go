// Copyright 2026 Han Li and contributors
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//   http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

package linux

import (
	"context"
	"encoding/json"
	"fmt"
	"path"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
	tc "github.com/testcontainers/testcontainers-go"

	"github.com/version-fox/vfox-flutter/tests/e2e/common"
)

// NOTE: the drift strings asserted here are the core's user-facing contract
// for `sdk.drift` (see `vfox doctor`), fed by the plugin's Fingerprint hook.
// If vfox rewords them, update this file and tests/e2e/windows/verify.go
// together.

// sdkDir prints the SDK root for the active flutter on PATH
// (was lib.sh sdk_dir).
func sdkDir(ctx context.Context, t *testing.T, ctr tc.Container) string {
	t.Helper()
	flutter := strings.TrimSpace(execOK(ctx, t, ctr, activated("command -v flutter")))
	return path.Dir(path.Dir(flutter))
}

// verifySdkLayout asserts the installed SDK shape: pristine for official, a
// git checkout with tracked engine pins for OpenHarmony.
func verifySdkLayout(ctx context.Context, t *testing.T, ctr tc.Container, flavor, sdk string) {
	t.Helper()
	if flavor == "official" {
		subject := execOK(ctx, t, ctr, fmt.Sprintf("git -C %q log --max-count=1 --format=%%s", sdk))
		require.NotContains(t, subject, "vfox install", "the official SDK carries no vfox commit")
		return
	}
	if code, out := execRun(ctx, t, ctr, fmt.Sprintf("test -d %q/.git", sdk)); code != 0 {
		t.Fatalf("the OpenHarmony SDK is not a git checkout\n--- output ---\n%s", out)
	}
	pins := execOK(ctx, t, ctr, fmt.Sprintf("git -C %q ls-files bin/internal/engine.version", sdk))
	if strings.TrimSpace(pins) == "" {
		t.Fatal("the OpenHarmony engine version pin is not tracked")
	}
	t.Log("PASS the OpenHarmony SDK is a git checkout with its engine pins tracked")
}

// verifyManifestDrift anchors the installed HEAD via the version's receipt
// (`.vfox-receipt.json`, written from the Fingerprint hook), proves `vfox use`
// reports `sdk.drift` exactly when the SDK moves (simulated `flutter upgrade`),
// and goes quiet again once restored.
func verifyManifestDrift(ctx context.Context, t *testing.T, ctr tc.Container, version, sdk string) {
	t.Helper()
	// sdk is the global link; the receipt lives in the version directory, the
	// parent of the real SDK directory, so resolve the link first.
	realSdk := strings.TrimSpace(execOK(ctx, t, ctr, fmt.Sprintf("readlink -f %q", sdk)))
	receiptPath := path.Dir(realSdk) + "/.vfox-receipt.json"
	raw := execOK(ctx, t, ctr, fmt.Sprintf("cat %q", receiptPath))
	var r common.Receipt
	if err := json.Unmarshal([]byte(raw), &r); err != nil {
		t.Fatalf("the .vfox-receipt.json is not valid JSON: %v\n--- actual ---\n%s", err, raw)
	}
	anchor := r.Facts["head"]
	if anchor == "" {
		t.Fatal("the receipt has no head fact")
	}
	t.Log("PASS the version carries a receipt with the Fingerprint head")

	installedHead := strings.TrimSpace(execOK(ctx, t, ctr, fmt.Sprintf("git -C %q rev-parse HEAD", sdk)))
	if anchor != installedHead {
		t.Fatalf("the receipt anchor %s does not match the installed git HEAD %s", anchor, installedHead)
	}
	t.Log("PASS the receipt anchor matches the installed git HEAD")

	use := func() string {
		return execOK(ctx, t, ctr, activated(fmt.Sprintf("vfox use --global flutter@%s", version)))
	}

	require.NotContains(t, use(), "has changed since vfox installed it", "a freshly installed SDK reports no drift")

	execOK(ctx, t, ctr, fmt.Sprintf("git -C %q commit --allow-empty --quiet -m 'simulated flutter upgrade'", sdk),
		"GIT_AUTHOR_NAME=e2e",
		"GIT_AUTHOR_EMAIL=e2e@vfox.flutter",
		"GIT_COMMITTER_NAME=e2e@vfox.flutter",
		"GIT_COMMITTER_EMAIL=e2e@vfox.flutter")
	driftedHead := strings.TrimSpace(execOK(ctx, t, ctr, fmt.Sprintf("git -C %q rev-parse HEAD", sdk)))

	short := func(h string) string {
		if len(h) > 12 {
			return h[:12] + "…"
		}
		return h
	}

	drifted := use()
	require.Contains(t, drifted, "has changed since vfox installed it", "drift warning")
	require.Contains(t, drifted, "head: "+short(anchor)+" -> "+short(driftedHead), "drift warning heads")
	require.Contains(t, drifted, "vfox install --reinstall flutter@"+version, "drift warning reinstall command")
	require.Contains(t, drifted, "vfox install flutter@<new-version>", "drift warning upgrade command")

	doctor := execOK(ctx, t, ctr, activated(fmt.Sprintf("vfox doctor flutter@%s", version)))
	require.Contains(t, doctor, "has changed since vfox installed it", "vfox doctor reports the same drift")

	execOK(ctx, t, ctr, fmt.Sprintf("git -C %q reset --quiet --hard %q", sdk, anchor))
	require.NotContains(t, use(), "has changed since vfox installed it", "a restored SDK reports no drift")
}

// verifyFirstRunMatchesOfficial proves a freshly installed archive SDK
// behaves like the official tarball flow from issue #37: the first flutter
// invocation must not rebuild the tool (`Building flutter tool...`).
// Source installs (no prebuilt flutter_tools.snapshot, e.g. linux/arm64)
// bootstrap on first run by design, so they skip the rebuild assertion;
// other flavors skip entirely. Must run as the first flutter invocation:
// verifyToolchain boots the toolchain afterwards.
func verifyFirstRunMatchesOfficial(ctx context.Context, t *testing.T, ctr tc.Container, flavor, sdk string) {
	t.Helper()
	if flavor != "official" {
		return
	}
	if strings.TrimSpace(execOK(ctx, t, ctr, "uname -m")) == "aarch64" {
		t.Log("SKIP first-run rebuild check: no prebuilt flutter_tools.snapshot (source install)")
		return
	}
	execOK(ctx, t, ctr, fmt.Sprintf("test -f %q/bin/cache/flutter_tools.snapshot", sdk))
	out := execRetry(ctx, t, ctr, "flutter --disable-analytics", activated("flutter --disable-analytics"))
	require.Contains(t, out, "Analytics reporting disabled", "flutter --disable-analytics")
	require.NotContains(t, out, "Building flutter tool", "a fresh archive SDK must not rebuild the Flutter tool (issue #37)")
	t.Log("PASS the first flutter run matches the official install (no tool rebuild)")
}

// verifyToolchain boots the toolchain (pub.dev reachable) and checks the
// dart/flutter versions agree with each other and the SDK checkout.
func verifyToolchain(ctx context.Context, t *testing.T, ctr tc.Container, version, sdk string) {
	t.Helper()
	execRetry(ctx, t, ctr, "pub.dev",
		"curl --fail --silent --show-error --location --max-time 20 --output /dev/null https://pub.dev/api/packages/args")
	dart := execRetry(ctx, t, ctr, "dart --version", activated("dart --version"))
	flutter := execRetry(ctx, t, ctr, "flutter --version", activated("flutter --version --no-version-check"))

	head := strings.TrimSpace(execOK(ctx, t, ctr, fmt.Sprintf("git -C %q rev-parse HEAD", sdk)))
	require.Contains(t, flutter, head[:10], "flutter --version revision")
	// Flutter takes its version from the tags of a checkout: a git-based install
	// without the release's tag reports 0.0.0-unknown.
	require.Contains(t, flutter, "Flutter "+version+" ", "flutter --version release")

	dartWant := common.ToolsDart(flutter)
	if dartWant == "" {
		t.Fatalf("flutter --version has no Tools line\n--- actual ---\n%s", flutter)
	}
	require.Contains(t, dart, dartWant, "dart --version")
}

// verifySdkMoved proves the SDK was installed on the file system storage.sdkPath names.
func verifySdkMoved(ctx context.Context, t *testing.T, ctr tc.Container, sdk string) {
	t.Helper()
	resolved := strings.TrimSpace(execOK(ctx, t, ctr, fmt.Sprintf("readlink -f %q", sdk)))
	require.True(t, strings.HasPrefix(resolved, sdksMount+"/"), "the SDK is not below %s: %s", sdksMount, resolved)
	t.Logf("PASS the git checkout was made on another file system, %s", resolved)
}

// oldestNativeRelease is the oldest release that the plugin installs from source on Linux
// ARM64: OLDEST_NATIVE_UNNAMED in lib/source.lua.
const oldestNativeRelease = "1.27.0-4.0.pre"

// verifyOldestNativeRelease installs that release and proves it runs with a native Dart SDK
// and reports its version.
func verifyOldestNativeRelease(ctx context.Context, t *testing.T, ctr tc.Container) {
	t.Helper()
	execRetry(ctx, t, ctr, "vfox install flutter@"+oldestNativeRelease,
		"vfox install flutter@"+oldestNativeRelease)
	execOK(ctx, t, ctr, activated("vfox use --global flutter@"+oldestNativeRelease))
	// The first run downloads the Dart SDK and builds the tool.
	execRetry(ctx, t, ctr, "the first flutter run", activated("flutter --version"))
	flutter := execRetry(ctx, t, ctr, "flutter --version", activated("flutter --version"))
	require.Contains(t, flutter, "Flutter "+oldestNativeRelease+" ", "flutter --version release")
	dart := execRetry(ctx, t, ctr, "dart --version", activated("dart --version"))
	require.Contains(t, dart, "linux_arm64", "a native Dart SDK")
	t.Logf("PASS flutter %s runs natively", oldestNativeRelease)
}
