from uartlib import *
import random

s = Sampler(SERIAL_PORT_NAME='/dev/cu.usbserial-8874292301991', DATA_BITS=64+64+64+135)

s.synchronize()
c = 0
cur = 0
while True:
    cur = cur + 1
    samp = s.get_sample()
    ones = (samp >> 263) & ((1 << 263) - 1)
    zeroes = (samp >> 199) & ((1 << 199) - 1)
    top = (samp >> 135) & ((1 << 64) - 1)
    mid = (samp >> 130) & ((1 << 5) - 1)
    bot = samp & ((1 << 130) - 1)
    msg = f"sync: {cur % 5}, ones: {ones}, zeroes: {zeroes}, cs falling count : {top}, copi: {mid:05b}, output data: {bot:x}"
    # if (mid != 0):
    #     print(f"{msg}, NONZERO")
    # else:
    #     print(msg)
    print(msg)
    