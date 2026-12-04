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
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
	tc "github.com/testcontainers/testcontainers-go"

	"github.com/version-fox/vfox-flutter/tests/e2e/common"
)

// Flutter defaults live in the common package; only Windows-specific
// locations stay here.
const (
	// vfoxMainStaged is where a main combo's container receives the vfox.exe
	// built from main (vfoxMainBuild): a tar entry relative to the container's
	// C:\ root, copied in through ContainerRequest.Files before it starts.
	vfoxMainStaged = "vfox-main/vfox.exe"

	// spacedVfoxHome is the default vfox home of a Windows account whose
	// name contains a space, the layout reported in
	// https://github.com/version-fox/vfox/issues/723 . Every combo runs
	// against it: vfox handles such paths since 1.0.13
	// (https://github.com/version-fox/vfox/pull/712), so both latest and
	// main carry the fix.
	spacedVfoxHome = `C:\Users\John Doe\.vfox`
)

// pwshQuote renders a single-quoted PowerShell string literal.
func pwshQuote(s string) string {
	return "'" + strings.ReplaceAll(s, "'", "''") + "'"
}

// releasesIndex mirrors the preflight probe for windows.
func releasesIndex(mirror string) string {
	return strings.TrimSuffix(mirror, "/") + "/flutter_infra_release/releases/releases_windows.json"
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
			"curl.exe -sS -L --max-time 20 -o NUL -w '%%{http_code}' %s", pwshQuote(index)))
		return common.CurlStatus(code, out), out
	})
}

// withEnv returns box.vars plus extra entries, without mutating the shared
// backing array.
func withEnv(box slotBox, extra ...string) []string {
	out := make([]string, 0, len(box.vars)+len(extra))
	out = append(out, box.vars...)
	return append(out, extra...)
}

// slotBox carries the per-combo isolated profile locations from setup.ps1
// plus the exec env overrides that apply them (each exec starts a fresh
// process, so the $env: assignments cannot persist and must ride along).
type slotBox struct {
	slot     string
	slotRoot string
	tmp      string
	workDir  string
	vfoxExe  string
	pluginZw string
	vars     []string
}

// setupSlotEnv replicates the slot isolation header of setup.ps1:
// USERPROFILE/TEMP/TMP point under vfox-e2e-runs\<slot>, while VFOX_HOME is
// spacedVfoxHome. Each combo runs in its own container, so combos sharing
// that path never share vfox state.
func setupSlotEnv(ctx context.Context, t *testing.T, ctr tc.Container, slot string) slotBox {
	t.Helper()
	userProfile := strings.TrimSpace(execOK(ctx, t, ctr, "$env:USERPROFILE"))
	containerPath := strings.TrimSpace(execOK(ctx, t, ctr, "$env:PATH"))
	procArch := strings.TrimSpace(execOK(ctx, t, ctr, "$env:PROCESSOR_ARCHITECTURE"))

	home := spacedVfoxHome
	box := slotBox{slot: slot}
	box.slotRoot = userProfile + `\vfox-e2e-runs\` + slot
	box.tmp = box.slotRoot + `\tmp`
	box.workDir = box.tmp + `\vfox-flutter-e2e`
	box.vfoxExe = box.workDir + `\vfox.exe`
	box.pluginZw = box.workDir + `\flutter.zip`
	box.vars = []string{
		"USERPROFILE=" + box.slotRoot,
		"VFOX_HOME=" + home,
		"TEMP=" + box.tmp,
		"TMP=" + box.tmp,
		"PATH=" + box.workDir + ";" + containerPath,
	}

	execOK(ctx, t, ctr, fmt.Sprintf(
		"New-Item -ItemType Directory -Force -Path %s | Out-Null; "+
			"New-Item -ItemType Directory -Force -Path %s | Out-Null; "+
			"New-Item -ItemType Directory -Force -Path %s | Out-Null",
		pwshQuote(box.tmp), pwshQuote(box.workDir), pwshQuote(home)))
	t.Logf("PASS slot %s isolated at %s (vfox home %s, arch %s)", slot, box.slotRoot, home, procArch)
	return box
}

// procArchOfContainer reports $env:PROCESSOR_ARCHITECTURE (AMD64/ARM64/x86).
func procArchOfContainer(ctx context.Context, t *testing.T, ctr tc.Container) string {
	t.Helper()
	return strings.TrimSpace(execOK(ctx, t, ctr, "$env:PROCESSOR_ARCHITECTURE"))
}

// curlRetry flags shared by every curl.exe download (was setup.ps1).
const curlRetry = "--retry 3 --retry-delay 5 --retry-all-errors"

// installVfoxRelease replicates Install-VfoxRelease: resolve the latest tag,
// download the windows zip, extract, and stage vfox.exe into the work dir.
func installVfoxRelease(ctx context.Context, t *testing.T, ctr tc.Container, box slotBox, procArch string) {
	t.Helper()
	effective := strings.TrimSpace(execOK(ctx, t, ctr,
		`curl.exe `+curlRetry+` -fsSLI -o NUL -w '%{url_effective}' https://github.com/version-fox/vfox/releases/latest`,
		box.vars...))
	parts := strings.Split(effective, "/tag/")
	tag := strings.TrimSpace(parts[len(parts)-1])
	if tag == "" {
		t.Fatalf("could not resolve the latest vfox tag from %q", effective)
	}
	vfoxArch := "x86_64"
	if procArch == "ARM64" {
		vfoxArch = "aarch64"
	}
	zipPath := box.workDir + `\vfox.zip`
	url := fmt.Sprintf("https://github.com/version-fox/vfox/releases/download/%s/vfox_%s_windows_%s.zip",
		tag, strings.TrimPrefix(tag, "v"), vfoxArch)
	execOK(ctx, t, ctr, fmt.Sprintf(
		"curl.exe %s -fsSL -o %s %s",
		curlRetry, pwshQuote(zipPath), pwshQuote(url)), box.vars...)
	execOK(ctx, t, ctr, fmt.Sprintf(
		"tar -xf %s -C %s; Remove-Item %s; "+
			"Copy-Item -Path (Get-ChildItem -Path %s -Recurse -Filter 'vfox.exe') -Destination %s",
		pwshQuote(zipPath), pwshQuote(box.workDir), pwshQuote(zipPath),
		pwshQuote(box.workDir), pwshQuote(box.vfoxExe)), box.vars...)
	t.Logf("PASS installed vfox %s (%s)", tag, vfoxArch)
}

// setupVfox installs vfox (a release, or stages the build of main the
// container received at vfoxMainStaged) and registers the local flutter
// plugin (was setup.ps1).
func setupVfox(ctx context.Context, t *testing.T, ctr tc.Container, box slotBox, vfoxVersion string) {
	t.Helper()
	if vfoxVersion == "main" {
		staged := `C:\` + strings.ReplaceAll(vfoxMainStaged, "/", `\`)
		execOK(ctx, t, ctr, fmt.Sprintf("Copy-Item -Path %s -Destination %s",
			pwshQuote(staged), pwshQuote(box.vfoxExe)), box.vars...)
	} else {
		installVfoxRelease(ctx, t, ctr, box, procArchOfContainer(ctx, t, ctr))
	}
	execOK(ctx, t, ctr, fmt.Sprintf(
		"tar -a -cf %s -C 'C:\\e2e' metadata.lua hooks lib",
		pwshQuote(box.pluginZw)), box.vars...)
	execOK(ctx, t, ctr,
		fmt.Sprintf("vfox add flutter --source %s", pwshQuote(box.pluginZw)), box.vars...)
}

// fetchActivation captures `vfox activate pwsh` once per container; the
// output is prepended to every later script via activated(), since each exec
// starts a fresh process and the $env: assignments cannot persist.
func fetchActivation(ctx context.Context, t *testing.T, ctr tc.Container, box slotBox) string {
	t.Helper()
	out := execOK(ctx, t, ctr, "vfox activate pwsh", box.vars...)
	if strings.TrimSpace(out) == "" {
		t.Fatal("vfox activate pwsh produced no output")
	}
	return out
}

// activated prepends captured activation code to a script.
func activated(activation, script string) string {
	return activation + "\r\n" + script
}

// activatedEnv is activated plus a fresh `vfox env` export. vfox's pwsh
// activation refreshes the toolchain env lazily through a prompt hook, which
// never runs in non-interactive `pwsh -Command` execs, so each call must pull
// the export explicitly (mirrors what the prompt hook itself runs).
// Only valid after a version is selected via `vfox use`.
func activatedEnv(activation, script string) string {
	return activation + "\r\n$__vfoxExport = vfox env -s pwsh | Out-String; " +
		"if ($__vfoxExport.Trim()) { Invoke-Expression -Command $__vfoxExport }\r\n" + script
}

// checkBogusMirrorRejected proves the plugin honours $FLUTTER_STORAGE_BASE_URL:
// installing through a bogus mirror must fail naming the host.
func checkBogusMirrorRejected(ctx context.Context, t *testing.T, ctr tc.Container, box slotBox, flavor, version string) {
	t.Helper()
	if flavor != "official" {
		return
	}
	code, out := execRun(ctx, t, ctr,
		fmt.Sprintf("vfox install %s", pwshQuote("flutter@"+version)),
		withEnv(box, "FLUTTER_STORAGE_BASE_URL="+common.BogusMirror)...)
	if code == 0 {
		t.Fatalf("bogus mirror install unexpectedly succeeded\n--- output ---\n%s", out)
	}
	require.Contains(t, out, "invalid.example.invalid", "bogus mirror error")
}

// checkMissingIndexReported points `vfox search` at a mirror that answers 404 for the release
// index: it must fail naming the address it asked and the variable the address comes from.
func checkMissingIndexReported(ctx context.Context, t *testing.T, ctr tc.Container, box slotBox, flavor string) {
	t.Helper()
	if flavor != "official" {
		return
	}
	code, out := execRun(ctx, t, ctr, "vfox search flutter",
		withEnv(box, "FLUTTER_STORAGE_BASE_URL="+common.MirrorWithoutIndex)...)
	if code == 0 {
		t.Fatalf("search through a mirror without the release index unexpectedly succeeded\n--- output ---\n%s", out)
	}
	require.Contains(t, out, releasesIndex(common.MirrorWithoutIndex)+" answered with status 404", "missing index error")
	require.Contains(t, out, "FLUTTER_STORAGE_BASE_URL", "missing index error")
}

// checkRetriesWait points gitcode.com at the container itself and expects an
// OpenHarmony install to give up only after the four waits of ten seconds
// between its five reads of the release list. The input of an exec is not a
// console, where `timeout /t` does not wait.
func checkRetriesWait(ctx context.Context, t *testing.T, ctr tc.Container, box slotBox, flavor, version string) {
	t.Helper()
	if flavor != "ohos" {
		return
	}
	hosts := pwshQuote(`C:\Windows\System32\drivers\etc\hosts`)
	saved := pwshQuote(box.tmp + `\hosts`)
	execOK(ctx, t, ctr, fmt.Sprintf(
		"Copy-Item -Path %s -Destination %s; "+
			"Add-Content -Path %s -Value '', '127.0.0.1 gitcode.com', '::1 gitcode.com'",
		hosts, saved, hosts), box.vars...)
	start := time.Now()
	code, out := execRun(ctx, t, ctr, fmt.Sprintf("vfox install %s", pwshQuote("flutter@"+version)), box.vars...)
	elapsed := time.Since(start)
	execOK(ctx, t, ctr, fmt.Sprintf("Copy-Item -Path %s -Destination %s", saved, hosts), box.vars...)
	if code == 0 {
		t.Fatalf("install without gitcode.com unexpectedly succeeded\n--- output ---\n%s", out)
	}
	require.Contains(t, out, "OpenHarmony releases are unavailable", "install without gitcode.com")
	require.GreaterOrEqual(t, elapsed, 40*time.Second,
		"the reads of the release list did not wait for each other\n--- output ---\n%s", out)
	t.Logf("PASS an install without gitcode.com gave up after %s", elapsed.Round(time.Second))
}

// checkBogusGithubMirrorRejected proves the plugin honours
// $VFOX_FLUTTER_GITHUB_MIRROR on ARM64, where official installs from git.
func checkBogusGithubMirrorRejected(ctx context.Context, t *testing.T, ctr tc.Container, box slotBox, flavor, version string) {
	t.Helper()
	if flavor != "official" {
		return
	}
	if procArchOfContainer(ctx, t, ctr) != "ARM64" {
		return
	}
	code, out := execRun(ctx, t, ctr,
		fmt.Sprintf("vfox install %s", pwshQuote("flutter@"+version)),
		withEnv(box, "VFOX_FLUTTER_GITHUB_MIRROR="+common.BogusMirror)...)
	if code == 0 {
		t.Fatalf("bogus GitHub mirror install unexpectedly succeeded\n--- output ---\n%s", out)
	}
	require.Contains(t, out, "invalid.example.invalid", "bogus GitHub mirror error")
}
