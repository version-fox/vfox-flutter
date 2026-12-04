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

package common

import (
	"bytes"
	"context"
	"testing"
)

// Only a mirror that cannot be asked is skipped: one that answers that it has no index
// is a failure.
func TestMirrorUnavailable(t *testing.T) {
	for status, want := range map[int]bool{
		0: true, 408: true, 429: true, 500: true, 502: true, 522: true, 524: true,
		200: false, 301: false, 401: false, 403: false, 404: false, 410: false,
	} {
		if got := MirrorUnavailable(status); got != want {
			t.Errorf("MirrorUnavailable(%d) = %v, want %v", status, got, want)
		}
	}
}

func TestCurlStatus(t *testing.T) {
	for _, c := range []struct {
		exit   int
		output string
		want   int
	}{
		{0, "200", 200},
		{0, "522\r\n", 522},
		{28, "curl: (28) Operation timed out after 20001 milliseconds\n000", 0},
		{6, "curl: (6) Could not resolve host: mirror.example", 0},
		{0, "", 0},
	} {
		if got := CurlStatus(c.exit, c.output); got != c.want {
			t.Errorf("CurlStatus(%d, %q) = %d, want %d", c.exit, c.output, got, c.want)
		}
	}
}

func TestPreflightMirrorPasses(t *testing.T) {
	t.Setenv("E2E_RETRY_ATTEMPTS", "")
	calls := 0
	PreflightMirror(context.Background(), t, "https://mirror.example/index.json", func() (int, string) {
		calls++
		return 200, "200"
	})
	if calls != 1 {
		t.Fatalf("asked %d times, want 1", calls)
	}
}

func TestPreflightMirrorSkipsAMirrorItCannotAsk(t *testing.T) {
	t.Setenv("E2E_RETRY_ATTEMPTS", "1")
	var written bytes.Buffer
	original := warnings
	warnings = &written
	t.Cleanup(func() { warnings = original })

	skipped := false
	t.Run("522", func(t *testing.T) {
		t.Cleanup(func() { skipped = t.Skipped() })
		PreflightMirror(context.Background(), t, "https://mirror.example/index.json", func() (int, string) {
			return 522, "522"
		})
		t.Error("PreflightMirror went on with a mirror it cannot ask")
	})
	if !skipped {
		t.Fatal("the combination was not skipped")
	}
	want := "::warning title=Combination skipped for an unavailable mirror::TestPreflightMirrorSkipsAMirrorItCannotAsk/522: " +
		"mirror https://mirror.example/index.json could not be asked in 1 attempt(s): HTTP 522\n"
	if got := written.String(); got != want {
		t.Fatalf("warning = %q, want %q", got, want)
	}
}
