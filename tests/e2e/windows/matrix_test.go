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
	"strings"
	"testing"
)

func TestMaxJobsDefault(t *testing.T) {
	t.Setenv("E2E_MAX_JOBS", "")
	// empty means unset-equivalent for maxJobs (Atoi fails -> default 2)
	if got := maxJobs(); got != 2 {
		t.Errorf("maxJobs = %d, want 2", got)
	}
	t.Setenv("E2E_MAX_JOBS", "0")
	if got := maxJobs(); got != 2 {
		t.Errorf("maxJobs(0) = %d, want 2 (clamped to default)", got)
	}
}

func TestReleasesIndex(t *testing.T) {
	got := releasesIndex("https://storage.flutter-io.cn/")
	want := "https://storage.flutter-io.cn/flutter_infra_release/releases/releases_windows.json"
	if got != want {
		t.Errorf("releasesIndex = %q, want %q", got, want)
	}
}

// The plugin leaves an ordinary Windows path bare and double-quotes any other,
// such as one with a space (lib/shell.lua), so the e2e home must keep its space
// for every combo to exercise that branch.
func TestSpacedVfoxHome(t *testing.T) {
	if !strings.Contains(spacedVfoxHome, " ") {
		t.Errorf("spacedVfoxHome = %q, want a path containing a space", spacedVfoxHome)
	}
}

func TestPwshQuote(t *testing.T) {
	if got := pwshQuote(`C:\a\b`); got != `'C:\a\b'` {
		t.Errorf("pwshQuote = %q", got)
	}
	if got := pwshQuote(`it's`); got != `'it''s'` {
		t.Errorf("pwshQuote escape = %q", got)
	}
	if got := winDir(`C:\sdk\bin\flutter.exe`); got != `C:\sdk\bin` {
		t.Errorf("winDir = %q", got)
	}
	if got := winDir(winDir(`C:\sdk\bin\flutter.exe`)); got != `C:\sdk` {
		t.Errorf("winDir x2 = %q", got)
	}
}
