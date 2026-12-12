package main

func (f Flag) Flip() Flag { return !f }

func (f Flag) Pick(yes, no int) int {
	if f {
		return yes
	}
	return no
}
