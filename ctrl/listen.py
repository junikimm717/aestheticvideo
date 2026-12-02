from uartlib import *
import random

s = Sampler(SERIAL_PORT_NAME='/dev/cu.usbserial-8874292301991', DATA_BITS=32)

s.synchronize()
c = 0
while True:
    print(s.get_sample())