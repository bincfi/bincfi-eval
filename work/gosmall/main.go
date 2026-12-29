// SPDX-License-Identifier: BSD-2-Clause
package main

import (
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"runtime"
	"sync"
	"time"
)

func fib(n int) int { if n < 2 { return n }; return fib(n-1) + fib(n-2) }

func main() {
	if len(os.Args) > 1 && os.Args[1] == "work" {
		// goroutines, channels, stack growth (deep recursion), GC, maps, interfaces, preemption
		var wg sync.WaitGroup
		res := make(chan [32]byte, 1000)
		for g := 0; g < 200; g++ {
			wg.Add(1)
			go func(g int) {
				defer wg.Done()
				m := map[string]int{}
				for i := 0; i < 2000; i++ { m[fmt.Sprint(g, i)] = i }
				_ = fib(18 + g%5)
				b, _ := json.Marshal(m)
				res <- sha256.Sum256(b)
			}(g)
		}
		go func() { wg.Wait(); close(res) }()
		n := 0
		for range res { n++ }
		t0 := time.Now(); for time.Since(t0) < 200*time.Millisecond { _ = fib(25) } // tight loop: async preemption
		runtime.GC()
		fmt.Println("work ok", n, runtime.NumGoroutine())
		return
	}
	http.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		h := sha256.Sum256([]byte(r.URL.Path))
		json.NewEncoder(w).Encode(map[string]any{"path": r.URL.Path, "h": fmt.Sprintf("%x", h[:4]), "fib": fib(15)})
	})
	fmt.Println("listening")
	http.ListenAndServe("127.0.0.1:"+os.Args[1], nil)
}
