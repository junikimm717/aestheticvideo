from uartlib import *
import random
import matplotlib.pyplot as plt

DATA = [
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
for i in range(10000):
    if i % 100 == 0:
        print(f"{i} samples taken...")
    cur = cur + 1
    samp = s.get_sample_dict()
    # s.print_sample_dict(samp)
    errors.append(error_set(samp["data"]))

print(f"Avg Errors: {sum(len(e) for e in errors) / len(errors)}")
print(f"# Samples with >0 errors: {len(list(e for e in errors if len(e) > 0))}")
print(f"# Samples with >1 errors: {len(list(e for e in errors if len(e) > 1))}")


errors_by_pos = [len(list(e for e in errors if i in e)) for i in range(1, 27)]
plt.bar(range(1, 27), errors_by_pos)
plt.savefig("error_positions.png")