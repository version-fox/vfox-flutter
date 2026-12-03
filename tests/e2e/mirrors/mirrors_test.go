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

// Package mirrors asks the mirrors of Flutter's storage that docs/mirror.md lists for what an
// install needs. A mirror can stop serving Flutter without a commit in this repository, which
// the other tests would run on, so the Mirrors workflow runs this one every day.
package mirrors

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/version-fox/vfox-flutter/tests/e2e/common"
)

// googleStorage is where Flutter publishes, and what the plugin asks without a mirror.
const googleStorage = "https://storage.googleapis.com"

var quotedAddress = regexp.MustCompile("`(https://[^`]+)`")

// listedMirrors returns the addresses in the table that a mirror page of docs/ begins with, the
// one of the mirrors of Flutter's storage. The tables after it are about other variables.
func listedMirrors(t *testing.T, page ...string) []string {
	t.Helper()
	text, err := os.ReadFile(filepath.Join(append([]string{"..", "..", "..", "docs"}, page...)...))
	require.NoError(t, err)
	var mirrors []string
	for line := range strings.Lines(string(text)) {
		if strings.HasPrefix(line, "## ") {
			break
		}
		if !strings.HasPrefix(line, "|") {
			continue
		}
		for _, match := range quotedAddress.FindAllStringSubmatch(line, -1) {
			mirrors = append(mirrors, match[1])
		}
	}
	return mirrors
}

// The daily check reads the English page, so the Chinese one has to list the same mirrors.
func TestListedMirrors(t *testing.T) {
	english := listedMirrors(t, "mirror.md")
	require.NotEmpty(t, english, "the first table of docs/mirror.md lists no mirror")
	require.Equal(t, english, listedMirrors(t, "zh-CN", "mirror.md"), "docs/zh-CN/mirror.md lists other mirrors")
}

// Every listed mirror, and Google's storage, serves the release index of each system and the
// archive of the release that the index calls stable.
func TestDocumentedMirrors(t *testing.T) {
	if testing.Short() {
		t.Skip("asks the mirrors over the network")
	}
	for _, mirror := range append([]string{googleStorage}, listedMirrors(t, "mirror.md")...) {
		for _, system := range []string{"linux", "macos", "windows"} {
			t.Run(common.Sanitize(strings.TrimPrefix(mirror, "https://"))+"_"+system, func(t *testing.T) {
				t.Parallel()
				checkMirror(t, mirror, system)
			})
		}
	}
}

func checkMirror(t *testing.T, mirror, system string) {
	t.Helper()
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Minute)
	defer cancel()
	releases := strings.TrimSuffix(mirror, "/") + "/flutter_infra_release/releases/"
	archives, err := stableArchives(ask(ctx, t, http.MethodGet, releases+"releases_"+system+".json"))
	require.NoError(t, err)
	for _, archive := range archives {
		ask(ctx, t, http.MethodHead, releases+archive)
	}
}

// stableArchives returns the archives of the release that an index calls stable. The index of
// macOS has one for each architecture.
func stableArchives(body string) ([]string, error) {
	var index struct {
		CurrentRelease struct {
			Stable string `json:"stable"`
		} `json:"current_release"`
		Releases []struct {
			Hash    string `json:"hash"`
			Channel string `json:"channel"`
			Archive string `json:"archive"`
		} `json:"releases"`
	}
	if err := json.Unmarshal([]byte(body), &index); err != nil {
		return nil, fmt.Errorf("not Flutter's release index: %w", err)
	}
	var archives []string
	for _, release := range index.Releases {
		if release.Hash == index.CurrentRelease.Stable && release.Channel == "stable" {
			archives = append(archives, release.Archive)
		}
	}
	if len(archives) == 0 {
		return nil, errors.New("the index names no archive of a stable release")
	}
	return archives, nil
}

func TestStableArchives(t *testing.T) {
	archives, err := stableArchives(`{"current_release": {"stable": "s"}, "releases": [
		{"hash": "s", "channel": "beta", "archive": "beta.zip"},
		{"hash": "s", "channel": "stable", "archive": "x64.zip"},
		{"hash": "s", "channel": "stable", "archive": "arm64.zip"},
		{"hash": "old", "channel": "stable", "archive": "old.zip"}
	]}`)
	require.NoError(t, err)
	require.Equal(t, []string{"x64.zip", "arm64.zip"}, archives)

	_, err = stableArchives("<html>")
	require.ErrorContains(t, err, "not Flutter's release index")
	_, err = stableArchives("{}")
	require.ErrorContains(t, err, "no archive of a stable release")
}

// ask sends a request, again after a failure, and returns the body of the answer with 200.
func ask(ctx context.Context, t *testing.T, method, url string) string {
	t.Helper()
	client := &http.Client{Timeout: time.Minute}
	return common.Retry(ctx, t, method+" "+url, func() (int, string) {
		request, err := http.NewRequestWithContext(ctx, method, url, nil)
		if err != nil {
			return 1, err.Error()
		}
		response, err := client.Do(request)
		if err != nil {
			return 1, err.Error()
		}
		defer func() { _ = response.Body.Close() }()
		body, err := io.ReadAll(response.Body)
		if err != nil {
			return 1, err.Error()
		}
		if response.StatusCode != http.StatusOK {
			return 1, fmt.Sprintf("%s answered %s: %.500s", url, response.Status, body)
		}
		return 0, string(body)
	})
}
