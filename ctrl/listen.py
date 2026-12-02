from uartlib import *
import random

s = Sampler(SERIAL_PORT_NAME='/dev/cu.usbserial-8874292301991', DATA_BITS=135+64)

s.synchronize()
c = 0
cur = 0
while True:
    cur = cur + 1
    samp = s.get_sample()
    top = (samp >> 135) & ((1 << 64) - 1)
    mid = (samp >> 130) & ((1 << 5) - 1)
    bot = samp & ((1 << 130) - 1)
    msg = f"sync: {cur % 5}, cs falling count : {top}, copi: {mid:05b}, output data: {bot:x}"
    # if (mid != 0):
    #     print(f"{msg}, NONZERO")
    # else:
    #     print(msg)
    print(msg)
    