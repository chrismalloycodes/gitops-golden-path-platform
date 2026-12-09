package main

import (
	"context"
	"encoding/json"
	"log/slog"
	"net/http"
	"os"
	"strconv"
	"time"

	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/codes"
	"go.opentelemetry.io/otel/metric"
	"go.opentelemetry.io/otel/trace"
)

type statusRecorder struct {
	http.ResponseWriter
	status int
}

func (r *statusRecorder) WriteHeader(code int) {
	r.status = code
	r.ResponseWriter.WriteHeader(code)
}

func instrumentHandler(tel *Telemetry, logger *slog.Logger, route string, next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		ctx, span := tel.Tracer.Start(
			r.Context(),
			"HTTP "+r.Method+" "+route,
			trace.WithAttributes(
				attribute.String("http.route", route),
				attribute.String("http.method", r.Method),
			),
		)
		defer span.End()

		rec := &statusRecorder{ResponseWriter: w, status: http.StatusOK}
		next(rec, r.WithContext(ctx))

		durationSec := time.Since(start).Seconds()
		attrs := metric.WithAttributes(
			attribute.String("http.route", route),
			attribute.String("http.method", r.Method),
			attribute.Int("http.status_code", rec.status),
		)

		tel.RequestCounter.Add(ctx, 1, attrs)
		tel.RequestDuration.Record(ctx, durationSec, attrs)

		if rec.status >= http.StatusInternalServerError {
			span.SetStatus(codes.Error, "server error")
		}

		spanCtx := span.SpanContext()
		logger.Info("request completed",
			"route", route,
			"method", r.Method,
			"status", rec.status,
			"durationMs", durationSec*1000,
			"traceId", spanCtx.TraceID().String(),
			"spanId", spanCtx.SpanID().String(),
		)
	}
}

func writeJSON(w http.ResponseWriter, code int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(code)
	_ = json.NewEncoder(w).Encode(payload)
}

func newRouter(tel *Telemetry, logger *slog.Logger) http.Handler {
	mux := http.NewServeMux()

	mux.HandleFunc("/healthz", instrumentHandler(tel, logger, "/healthz", func(w http.ResponseWriter, _ *http.Request) {
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	}))

	mux.HandleFunc("/readyz", instrumentHandler(tel, logger, "/readyz", func(w http.ResponseWriter, _ *http.Request) {
		writeJSON(w, http.StatusOK, map[string]string{"status": "ready"})
	}))

	mux.HandleFunc("/work", instrumentHandler(tel, logger, "/work", func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Query().Get("fail") == "true" {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "simulated failure"})
			return
		}
		if delayStr := r.URL.Query().Get("delay_ms"); delayStr != "" {
			if delayMs, err := strconv.Atoi(delayStr); err == nil && delayMs > 0 && delayMs <= 5000 {
				time.Sleep(time.Duration(delayMs) * time.Millisecond)
			}
		}
		writeJSON(w, http.StatusOK, map[string]string{"status": "completed"})
	}))

	return mux
}

func main() {
	ctx := context.Background()
	logger := slog.New(slog.NewJSONHandler(os.Stdout, nil))

	tel, err := initTelemetry(ctx, "go-telemetry-service", os.Stdout)
	if err != nil {
		logger.Error("failed to initialize telemetry", "error", err)
		os.Exit(1)
	}
	defer func() {
		if shutdownErr := tel.Shutdown(ctx); shutdownErr != nil {
			logger.Error("telemetry shutdown error", "error", shutdownErr)
		}
	}()

	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}

	srv := &http.Server{
		Addr:              ":" + port,
		Handler:           newRouter(tel, logger),
		ReadHeaderTimeout: 5 * time.Second,
	}

	logger.Info("starting go-telemetry-service", "addr", srv.Addr)
	if err := srv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
		logger.Error("server failed", "error", err)
		os.Exit(1)
	}
}
