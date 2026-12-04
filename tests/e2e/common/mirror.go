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

// The preflight of a mirror, shared by the Linux and Windows container suites.
//
// A mirror is somebody else's server, and one for China can be out of reach of the
// runners while it serves its users. A combination that cannot ask its mirror is
// skipped, so that it holds up no change; a mirror that answers and does not serve
// Flutter still fails it.
package common

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"os"
	"strconv"
	"strings"
	"testing"
)

// warnings is where PreflightMirror writes its workflow command: GitHub Actions reads
// those from the output of a step.
var warnings io.Writer = os.Stdout

// PreflightMirror asks for the release index of a combination's mirror, at the URL index,
// before anything is installed through it, as often as Retry runs a command. ask returns
// the status of one request, 0 without an answer. 200 passes. A mirror that cannot be
// asked (MirrorUnavailable) skips the test, with a warning on the workflow run, so that
// nobody takes it for tested. Any other answer, such as the 404 of a mirror that stopped
// serving Flutter, fails it.
func PreflightMirror(ctx context.Context, t *testing.T, index string, ask func() (status int, output string)) {
	t.Helper()
	status := 0
	output, _, attempts, err := retryRun(ctx, t, "mirror "+index, func() (int, string) {
		var out string
		status, out = ask()
		if status == http.StatusOK {
			return 0, out
		}
		return 1, out
	})
	answer := "no answer"
	if status != 0 {
		answer = "HTTP " + strconv.Itoa(status)
	}
	switch {
	case err == nil:
		t.Logf("PASS mirror %s serves the releases index", index)
	case ctx.Err() != nil:
		t.Fatalf("mirror %s: %v", index, ctx.Err())
	case MirrorUnavailable(status):
		reason := fmt.Sprintf("mirror %s could not be asked in %d attempt(s): %s", index, attempts, answer)
		// GitHub separates the properties of a command with commas: the title has none.
		_, _ = fmt.Fprintf(warnings, "::warning title=Combination skipped for an unavailable mirror::%s: %s\n", t.Name(), reason)
		t.Skip(reason)
	default:
		t.Fatalf("mirror %s does not serve the releases index: %s in %d attempt(s)\n--- output ---\n%s",
			index, answer, attempts, output)
	}
}

// MirrorUnavailable reports whether a status says only that the mirror cannot be asked
// now: none (0), a request timeout, a rate limit, or an error of the server.
func MirrorUnavailable(status int) bool {
	return status == 0 || status == http.StatusRequestTimeout || status == http.StatusTooManyRequests ||
		status >= http.StatusInternalServerError
}

// CurlStatus reads the status that `curl --write-out '%{http_code}'` printed last, or 0
// when curl failed: then there is no answer to judge.
func CurlStatus(exit int, output string) int {
	fields := strings.Fields(output)
	if exit != 0 || len(fields) == 0 {
		return 0
	}
	status, err := strconv.Atoi(fields[len(fields)-1])
	if err != nil {
		return 0
	}
	return status
}
