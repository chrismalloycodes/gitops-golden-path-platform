package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestHealthAndReadyEndpoints(t *testing.T) {
	handler := newRouter("test-v1")

	for _, path := range []string{"/healthz", "/readyz"} {
		req := httptest.NewRequest(http.MethodGet, path, nil)
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)

		if rec.Code != http.StatusOK {
			t.Fatalf("%s returned status %d, expected 200", path, rec.Code)
		}

		var body statusResponse
		if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
			t.Fatalf("failed to decode JSON for %s: %v", path, err)
		}
		if body.Status == "" || body.Service != "go-telemetry-service" {
			t.Fatalf("unexpected payload for %s: %+v", path, body)
		}
	}
}
