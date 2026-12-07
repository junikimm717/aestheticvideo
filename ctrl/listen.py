from uartlib import *
import random

DATA = [
    ("ones", 64, "d"),
    ("zeroes", 64, "d"),
    ("cs falling count", 64, "d"),
    ("copi", 130, "032x"),
    ("output", 5, "b")
]

s = Sampler(SERIAL_PORT_NAME='/dev/cu.usbserial-8874292301991', DATA = DATA)



s.synchronize()
c = 0
cur = 0
while True:
    cur = cur + 1
    samp = s.get_sample_dict()
    s.print_sample_dict(samp)
    