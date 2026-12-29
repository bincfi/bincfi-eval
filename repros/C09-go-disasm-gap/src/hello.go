// SPDX-License-Identifier: BSD-2-Clause
package main

import (
	"fmt"
	"os"
	"strings"
)

func main() {
	m := map[string]int{}
	for _, w := range strings.Fields("a b c a b a") {
		m[w]++
	}
	fmt.Println("hello", len(os.Args), m["a"])
}
