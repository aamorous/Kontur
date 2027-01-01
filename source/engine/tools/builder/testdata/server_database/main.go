// Real migration entry used by server_database.py; no shell and no DB URL argv.
package main

import (
	"context"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"
)

func sql(arguments ...string) {
	command := exec.Command(os.Getenv("KONTUR_TEST_PSQL"), arguments...)
	connection, err := url.Parse(os.Getenv("DATABASE_URL"))
	if err != nil || connection.Hostname() == "" || connection.User == nil {
		panic("invalid fixture database environment")
	}
	command.Env = append(os.Environ(), "PGHOST="+connection.Hostname(), "PGPORT="+connection.Port(),
		"PGUSER="+connection.User.Username(), "PGDATABASE="+strings.TrimPrefix(connection.Path, "/"), "PGSSLMODE=disable")
	command.Stdout, command.Stderr = os.Stdout, os.Stderr
	if err := command.Run(); err != nil {
		panic(err)
	}
}

func main() {
	if len(os.Args) > 1 && os.Args[1] == "-fail-migrate" {
		os.Exit(17)
	}
	if len(os.Args) > 1 && os.Args[1] == "-migrate" {
		files, err := filepath.Glob("migrations/*.sql")
		if err != nil || len(files) != 1 {
			panic("expected one generated migration")
		}
		sql("-X", "--set=ON_ERROR_STOP=on", "--single-transaction", "--file", files[0])
		sql("-X", "--set=ON_ERROR_STOP=on", "--command", "INSERT INTO players(name) VALUES ('persisted');")
		return
	}
	server := &http.Server{Addr: os.Getenv("ADDR"), Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { _, _ = w.Write([]byte("ready")) })}
	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	go func() {
		<-stop
		ctx, cancel := context.WithTimeout(context.Background(), time.Second*3)
		defer cancel()
		_ = server.Shutdown(ctx)
	}()
	if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
		panic(err)
	}
}
