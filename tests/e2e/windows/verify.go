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

package windows

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
	tc "github.com/testcontainers/testcontainers-go"

	"github.com/version-fox/vfox-flutter/tests/e2e/common"
)

// NOTE: the drift strings asserted here are the core's user-facing contract
// for `sdk.drift` (see `vfox doctor`), fed by the plugin's Fingerprint hook.
// If vfox rewords them, update this file and tests/e2e/linux/verify.go
// together.

// winDir is filepath.Dir for container paths, which always use backslashes
// even when the test binary itself runs on a non-Windows host.
func winDir(p string) string {
	p = strings.TrimSuffix(strings.TrimSpace(p), `\`)
	if i := strings.LastIndexByte(p, '\\'); i >= 0 {
		return p[:i]
	}
	return p
}

// verifyDetect puts a stand-in SDK where mise keeps one, below a directory
// named R&D, and expects `vfox link --detect` to find it: cmd.exe ends a
// command at a bare `&`.
func verifyDetect(ctx context.Context, t *testing.T, ctr tc.Container, box slotBox) {
	t.Helper()
	data := box.workDir + `\R&D`
	sdk := data + `\installs\flutter\0.0.1`
	// Laid out as new releases are: the release is recorded by the Flutter tool,
	// and there is no root `version` file.
	execOK(ctx, t, ctr, fmt.Sprintf(
		"New-Item -ItemType Directory -Force -Path %s | Out-Null; "+
			"New-Item -ItemType File -Force -Path %s | Out-Null; "+
			"@{ frameworkVersion = '0.0.1' } | ConvertTo-Json | Set-Content -Path %s",
		pwshQuote(sdk+`\bin\cache`), pwshQuote(sdk+`\bin\flutter.bat`), pwshQuote(sdk+`\bin\cache\flutter.version.json`)),
		box.vars...)
	// Without -y a shell that is not interactive lists what was found, links
	// nothing and exits non-zero.
	_, out := execRun(ctx, t, ctr, "vfox link --detect flutter", withEnv(box, "MISE_DATA_DIR="+data)...)
	require.Contains(t, out, "flutter@0.0.1  "+sdk, "detect below a directory with an &")
	t.Log("PASS vfox link --detect finds an SDK below a directory with an &")
}

// sdkDir prints the SDK root for the active flutter on PATH: the parent of
// the parent of the flutter application (was verify.Tests.ps1 BeforeAll).
func sdkDir(ctx context.Context, t *testing.T, ctr tc.Container, box slotBox, activation string) string {
	t.Helper()
	flutter := strings.TrimSpace(execOK(ctx, t, ctr,
		activatedEnv(activation, "(Get-Command flutter -CommandType Application | Select-Object -First 1).Source"),
		box.vars...))
	return winDir(winDir(flutter))
}

// verifySdkLayout asserts the installed SDK shape: pristine for official, a
// git checkout with tracked engine pins for OpenHarmony.
func verifySdkLayout(ctx context.Context, t *testing.T, ctr tc.Container, box slotBox, flavor, sdk string) {
	t.Helper()
	if flavor == "official" {
		subject := execOK(ctx, t, ctr,
			"git -C "+pwshQuote(sdk)+" log -1 --format=%s", box.vars...)
		require.NotContains(t, subject, "vfox install", "the official SDK carries no vfox commit")
		return
	}
	isGit := strings.TrimSpace(execOK(ctx, t, ctr,
		"Test-Path "+pwshQuote(sdk+`\.git`), box.vars...))
	require.Equal(t, "True", isGit, "the OpenHarmony SDK is not a git checkout")
	pins := execOK(ctx, t, ctr,
		"git -C "+pwshQuote(sdk)+" ls-files bin/internal/engine.version", box.vars...)
	require.Contains(t, pins, "bin/internal/engine.version", "the OpenHarmony engine version pin is not tracked")
	t.Log("PASS the OpenHarmony SDK is a git checkout with its engine pins tracked")
}

// receiptAnchor reads the version's receipt (`.vfox-receipt.json`, written
// from the Fingerprint hook) and returns its head fact. sdk is the global
// link; the receipt lives in the version directory, the parent of the real
// SDK directory, so resolve the link target first.
func receiptAnchor(ctx context.Context, t *testing.T, ctr tc.Container, box slotBox, sdk string) string {
	t.Helper()
	target := strings.TrimSpace(execOK(ctx, t, ctr,
		"(Get-Item "+pwshQuote(sdk)+").Target", box.vars...))
	versionDir := winDir(target)
	raw := execOK(ctx, t, ctr,
		"Get-Content -Raw "+pwshQuote(versionDir+`\.vfox-receipt.json`), box.vars...)
	var r common.Receipt
	if err := json.Unmarshal([]byte(raw), &r); err != nil {
		t.Fatalf("the .vfox-receipt.json is not valid JSON: %v\n--- actual ---\n%s", err, raw)
	}
	require.NotEmpty(t, r.Facts["head"], "the receipt has no head fact")
	return r.Facts["head"]
}

// shortHead shortens a commit the way vfox does in the drift message.
func shortHead(h string) string {
	if len(h) > 12 {
		return h[:12] + "…"
	}
	return h
}

// verifyManifestDrift anchors the installed HEAD via the version's receipt,
// proves `vfox use` reports `sdk.drift` exactly when the SDK moves (simulated
// `flutter upgrade`), and goes quiet again once restored.
func verifyManifestDrift(ctx context.Context, t *testing.T, ctr tc.Container, box slotBox, activation, version, sdk string) {
	t.Helper()
	anchor := receiptAnchor(ctx, t, ctr, box, sdk)
	t.Log("PASS the version carries a receipt with the Fingerprint head")

	installedHead := strings.TrimSpace(execOK(ctx, t, ctr,
		"git -C "+pwshQuote(sdk)+" rev-parse HEAD", box.vars...))
	require.Equal(t, installedHead, anchor, "the receipt anchor does not match the installed git HEAD")
	t.Log("PASS the receipt anchor matches the installed git HEAD")

	use := func() string {
		return execOK(ctx, t, ctr,
			activatedEnv(activation, fmt.Sprintf("vfox use --global %s", pwshQuote("flutter@"+version))),
			box.vars...)
	}

	require.NotContains(t, use(), "has changed since vfox installed it", "a freshly installed SDK reports no drift")

	execOK(ctx, t, ctr,
		"git -C "+pwshQuote(sdk)+" commit --allow-empty -q -m 'simulated flutter upgrade'",
		withEnv(box,
			"GIT_AUTHOR_NAME=e2e",
			"GIT_AUTHOR_EMAIL=e2e@vfox.flutter",
			"GIT_COMMITTER_NAME=e2e",
			"GIT_COMMITTER_EMAIL=e2e@vfox.flutter")...)
	driftedHead := strings.TrimSpace(execOK(ctx, t, ctr,
		"git -C "+pwshQuote(sdk)+" rev-parse HEAD", box.vars...))

	drifted := use()
	require.Contains(t, drifted, "has changed since vfox installed it", "drift warning")
	require.Contains(t, drifted, "head: "+shortHead(anchor)+" -> "+shortHead(driftedHead), "drift warning heads")
	require.Contains(t, drifted, "vfox install --reinstall flutter@"+version, "drift warning reinstall command")
	require.Contains(t, drifted, "vfox install flutter@<new-version>", "drift warning upgrade command")

	doctor := execOK(ctx, t, ctr,
		activatedEnv(activation, fmt.Sprintf("vfox doctor %s", pwshQuote("flutter@"+version))),
		box.vars...)
	require.Contains(t, doctor, "has changed since vfox installed it", "vfox doctor reports the same drift")

	execOK(ctx, t, ctr,
		"git -C "+pwshQuote(sdk)+" reset -q --hard "+pwshQuote(anchor), box.vars...)
	require.NotContains(t, use(), "has changed since vfox installed it", "a restored SDK reports no drift")
}

// NOTE: there is deliberately no first-run rebuild check on Windows.
// Issue #37 is Linux-specific: the Linux tarball ships a flutter_tools.stamp
// matching its git HEAD, so the official first run skips the tool rebuild.
// The Windows release zip instead ships a stale stamp (e.g. 3.47.5 carries
// "fa78ae3..." while its HEAD is 6a19cca...), so the official Windows
// first run always rebuilds too and vfox already matches it.

// verifyToolchain boots the toolchain (pub.dev reachable) and checks the
// dart/flutter versions agree with each other and the SDK checkout.
func verifyToolchain(ctx context.Context, t *testing.T, ctr tc.Container, box slotBox, activation, version, sdk string) {
	t.Helper()
	execRetry(ctx, t, ctr, "pub.dev",
		"curl.exe -fsSL --max-time 20 -o NUL https://pub.dev/api/packages/args",
		box.vars...)
	dart := execRetry(ctx, t, ctr, "dart --version",
		activatedEnv(activation, "dart --version"), box.vars...)
	flutter := execRetry(ctx, t, ctr, "flutter --version",
		activatedEnv(activation, "flutter --version --no-version-check"), box.vars...)

	head := strings.TrimSpace(execOK(ctx, t, ctr,
		"git -C "+pwshQuote(sdk)+" rev-parse HEAD", box.vars...))
	require.Contains(t, flutter, head[:10], "flutter --version revision")
	// Flutter takes its version from the tags of a checkout: a git-based install
	// without the release's tag reports 0.0.0-unknown.
	require.Contains(t, flutter, "Flutter "+version+" ", "flutter --version release")

	dartWant := common.ToolsDart(flutter)
	require.NotEmpty(t, dartWant, "flutter --version has no Tools line:\n"+flutter)
	require.Contains(t, dart, dartWant, "dart --version")
}
