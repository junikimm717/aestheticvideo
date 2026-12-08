from uartlib import *
import random
import matplotlib.pyplot as plt
import numpy as np

DATA = [
    ("correct block count", 64, "d"),
    ("block count", 64, "d"),
    ("valid ecc data count", 64, "d"),
    ("correct ecc data count", 64, "d"),
    ("cs falling count", 64, "d"),
    ("copi", 5, "05b"), 
    ("data", 130, "0130b"), 
]

s = Sampler(SERIAL_PORT_NAME='/dev/cu.usbserial-8874292301991', DATA = DATA)

def error_set(n):
    chunks = [(n >> (5 * i)) & 31 for i in range(26)]
    return set(range(1, 27)) - set(chunks)

s.synchronize()
c = 0
cur = 0
errors = []
valid_ecc_count = 0
correct_ecc_count = 0
block_count = 0
correct_block_count = 0
cur = 0
for _ in range(10000):
    cur = cur + 1
    if cur % 100 == 0:
        print(f"{cur} samples taken...")
    samp = s.get_sample_dict()
    # s.print_sample_dict(samp)
    errors.append(error_set(samp["data"]))
    valid_ecc_count = samp["valid ecc data count"]
    correct_ecc_count = samp["correct ecc data count"]
    block_count = samp["block count"]
    correct_block_count = samp["correct block count"]

print(f"Avg Errors: {sum(len(e) for e in errors) / len(errors)}")
print(f"# Samples with >0 errors: {len(list(e for e in errors if len(e) > 0))}")
print(f"# Samples with >1 errors: {len(list(e for e in errors if len(e) > 1))}")
print(f"Number of valid ecc data received: {valid_ecc_count}")
print(f"Number of correct ecc data received: {correct_ecc_count}")
print(f"Number of blocks: {block_count}")
print(f"Number of correct blocks: {correct_block_count}")


errors_by_pos = [len(list(e for e in errors if i in e)) for i in range(1, 27)]
plt.bar(range(1, 27), errors_by_pos)
plt.savefig("plots/error_positions.png")

plt.plot(np.convolve([len(e) > 0 for e in errors], np.ones(1000), 'valid'))
plt.savefig("plots/error_rate.png")