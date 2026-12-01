package faults

import (
	"context"
	"io"
	"net"
	"sync/atomic"
)

// TCPProxy forwards bytes until Block is enabled. It is useful for local split-brain
// experiments where changing iptables requires root privileges.
type TCPProxy struct {
	listen, target string
	blocked        atomic.Bool
	ln             net.Listener
}

func NewTCPProxy(listen, target string) *TCPProxy { return &TCPProxy{listen: listen, target: target} }
func (p *TCPProxy) Start(ctx context.Context) error {
	ln, e := net.Listen("tcp", p.listen)
	if e != nil {
		return e
	}
	p.ln = ln
	go func() { <-ctx.Done(); _ = ln.Close() }()
	for {
		c, e := ln.Accept()
		if e != nil {
			return e
		}
		go p.handle(c)
	}
}
func (p *TCPProxy) Block()   { p.blocked.Store(true) }
func (p *TCPProxy) Unblock() { p.blocked.Store(false) }
func (p *TCPProxy) Close() error {
	if p.ln != nil {
		return p.ln.Close()
	}
	return nil
}
func (p *TCPProxy) handle(client net.Conn) {
	defer client.Close()
	if p.blocked.Load() {
		return
	}
	server, e := net.Dial("tcp", p.target)
	if e != nil {
		return
	}
	defer server.Close()
	done := make(chan struct{}, 2)
	go func() { _, _ = io.Copy(server, client); done <- struct{}{} }()
	go func() { _, _ = io.Copy(client, server); done <- struct{}{} }()
	<-done
}
