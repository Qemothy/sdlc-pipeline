package main

import "testing"

func TestFixture(t *testing.T) {
	if 1 != 1 {
		t.Fatal("unexpected")
	}
}
