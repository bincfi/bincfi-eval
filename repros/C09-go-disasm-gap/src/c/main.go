// SPDX-License-Identifier: BSD-2-Clause
package main

import (
	"crypto/sha256"
	"fmt"
)

func main() {
	fmt.Printf("hello %x\n", sha256.Sum256([]byte("abc")))
}
