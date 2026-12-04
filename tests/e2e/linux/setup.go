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
	"fmt"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
	tc "github.com/testcontainers/testcontainers-go"

	"github.com/version-fox/vfox-flutter/tests/e2e/common"
)

// releasesIndex mirrors config.sh releases_index_for_mirror for linux.
func releasesIndex(mirror string) string {
	return strings.TrimSuffix(mirror, "/") + "/flutter_infra_release/releases/releases_linux.json"
}

// checkMirrorReachable asks the mirror of a combination for the release index before
// anything is installed through it. Both flavours download from $FLUTTER_STORAGE_BASE_URL,
// the OpenHarmony one its Dart SDK and engine. See common.PreflightMirror.
func checkMirrorReachable(ctx context.Context, t *testing.T, ctr tc.Container, mirror string) {
	t.Helper()
	if mirror == "default" {
		return
	}
	index := releasesIndex(mirror)
	common.PreflightMirror(ctx, t, index, func() (int, string) {
		code, out := execRun(ctx, t, ctr, fmt.Sprintf(
			"curl --silent --show-error --location --max-time 20 --output /dev/null --write-out '%%{http_code}' %q", index))
		return common.CurlStatus(code, out), out
	})
}

// setupVfox installs vfox (release, or builds main with the in-image Go
// toolchain) and registers the local flutter plugin.
func setupVfox(ctx context.Context, t *testing.T, ctr tc.Container, vfoxVersion string) {
	t.Helper()
	work := strings.TrimSpace(execOK(ctx, t, ctr, "mktemp --directory"))
	// The container is removed after the test, but clean up anyway so
	// repeated local runs don't leak /tmp.
	defer func() {
		_, _ = execRun(ctx, t, ctr, fmt.Sprintf("rm --recursive --force %q", work))
	}()

	if vfoxVersion == "main" {
		execOK(ctx, t, ctr, fmt.Sprintf(
			"git clone --depth 1 https://github.com/version-fox/vfox %q/src && (cd %q/src && CGO_ENABLED=0 go build -trimpath -o /usr/local/bin/vfox .)",
			work, work))
	} else {
		// pipefail: a download that fails would else pass as a script that did nothing.
		execOK(ctx, t, ctr,
			"set -o pipefail; curl --fail --silent --show-error --location https://raw.githubusercontent.com/version-fox/vfox/main/install.sh | bash")
	}
	execOK(ctx, t, ctr, fmt.Sprintf(
		"(cd /e2e && zip -qr %q/flutter.zip metadata.lua hooks lib) && vfox add flutter --source %q/flutter.zip",
		work, work))
}

// checkBogusMirrorRejected proves the plugin honours $FLUTTER_STORAGE_BASE_URL:
// installing through a bogus mirror must fail naming the host.
func checkBogusMirrorRejected(ctx context.Context, t *testing.T, ctr tc.Container, flavor, version string) {
	t.Helper()
	if flavor != "official" {
		return
	}
	bogus := "https://invalid.example.invalid"
	code, out := execRun(ctx, t, ctr,
		fmt.Sprintf("vfox install flutter@%s", version),
		"FLUTTER_STORAGE_BASE_URL="+bogus)
	if code == 0 {
		t.Fatalf("bogus mirror install unexpectedly succeeded\n--- output ---\n%s", out)
	}
	require.Contains(t, out, "invalid.example.invalid", "bogus mirror error")
}

// checkMissingIndexReported points `vfox search` at a mirror that answers 404 for the release
// index: it must fail naming the address it asked and the variable the address comes from.
func checkMissingIndexReported(ctx context.Context, t *testing.T, ctr tc.Container, flavor string) {
	t.Helper()
	if flavor != "official" {
		return
	}
	code, out := execRun(ctx, t, ctr, "vfox search flutter",
		"FLUTTER_STORAGE_BASE_URL="+common.MirrorWithoutIndex)
	if code == 0 {
		t.Fatalf("search through a mirror without the release index unexpectedly succeeded\n--- output ---\n%s", out)
	}
	require.Contains(t, out, releasesIndex(common.MirrorWithoutIndex)+" answered with status 404", "missing index error")
	require.Contains(t, out, "FLUTTER_STORAGE_BASE_URL", "missing index error")
}

// checkBogusGithubMirrorRejected proves the plugin honours
// $VFOX_FLUTTER_GITHUB_MIRROR on ARM64, where official installs from git.
func checkBogusGithubMirrorRejected(ctx context.Context, t *testing.T, ctr tc.Container, flavor, version string) {
	t.Helper()
	if flavor != "official" {
		return
	}
	machine := strings.TrimSpace(execOK(ctx, t, ctr, "uname --machine"))
	if machine != "aarch64" {
		return
	}
	bogus := "https://invalid.example.invalid"
	code, out := execRun(ctx, t, ctr,
		fmt.Sprintf("vfox install flutter@%s", version),
		"VFOX_FLUTTER_GITHUB_MIRROR="+bogus)
	if code == 0 {
		t.Fatalf("bogus GitHub mirror install unexpectedly succeeded\n--- output ---\n%s", out)
	}
	require.Contains(t, out, "invalid.example.invalid", "bogus GitHub mirror error")
}

// sdksMount is a file system of its own in each container.
const sdksMount = "/vfox-sdks"

// moveSdks sets vfox's storage.sdkPath to another file system than its home: a git checkout
// has to be made there, since vfox cannot move one across file systems (vfox#878).
func moveSdks(ctx context.Context, t *testing.T, ctr tc.Container) {
	t.Helper()
	execOK(ctx, t, ctr, "vfox config storage.sdkPath "+sdksMount)
}

// checkMirrorWithoutCommitRejected proves that a source install takes the release's commit
// from the mirror and nothing else, and that vfox keeps nothing of the install that fails.
func checkMirrorWithoutCommitRejected(ctx context.Context, t *testing.T, ctr tc.Container, flavor, version string) {
	t.Helper()
	if flavor != "official" {
		return
	}
	if machine := strings.TrimSpace(execOK(ctx, t, ctr, "uname --machine")); machine != "aarch64" {
		return
	}
	// A mirror that answers, and has no commit at all.
	execOK(ctx, t, ctr, `git init --quiet --bare "/tmp/mirror/https:/github.com/flutter/flutter.git"`)
	code, out := execRun(ctx, t, ctr,
		fmt.Sprintf("vfox install flutter@%s", version),
		"VFOX_FLUTTER_GITHUB_MIRROR=file:///tmp/mirror/")
	if code == 0 {
		t.Fatalf("an install from a mirror without the commit unexpectedly succeeded\n--- output ---\n%s", out)
	}
	require.Contains(t, out, "failed to fetch ", "mirror without the commit")
	execOK(ctx, t, ctr, fmt.Sprintf("test ! -e %s/flutter/v-%s/flutter-%s", sdksMount, version, version))
}
