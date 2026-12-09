package main

import (
	"context"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestTelemetryEndpoints(t *testing.T) {
	ctx := context.Background()
	tel, err := initTelemetry(ctx, "go-telemetry-service-test", io.Discard)
	if err != nil {
		t.Fatalf("initTelemetry failed: %v", err)
	}
	defer func() { _ = tel.Shutdown(ctx) }()

	logger := slog.New(slog.NewJSONHandler(io.Discard, nil))
	router := newRouter(tel, logger)

	for _, path := range []string{"/healthz", "/readyz", "/work"} {
		req := httptest.NewRequest(http.MethodGet, path, nil)
		rec := httptest.NewRecorder()
		router.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("expected 200 for %s, got %d", path, rec.Code)
		}
	}

	failReq := httptest.NewRequest(http.MethodGet, "/work?fail=true", nil)
	failRec := httptest.NewRecorder()
	router.ServeHTTP(failRec, failReq)
	if failRec.Code != http.StatusInternalServerError {
		t.Fatalf("expected 500 for /work?fail=true, got %d", failRec.Code)
	}
}
