PROTO=../benchmark/benchmark/contract/proto/shogi.proto
PROTOC?=protoc

.PHONY: proto build test run
proto:
	PATH="$(HOME)/go/bin:$(PATH)" $(PROTOC) --go_out=gen/shogipb --go_opt=paths=source_relative --go-grpc_out=gen/shogipb --go-grpc_opt=paths=source_relative -I ../benchmark/benchmark/contract/proto $(PROTO)

build:
	go build ./cmd/harness

test:
	go test ./...

run:
	go run ./cmd/harness --target localhost:50051 --scenario smoke
