from cocotb.triggers import Timer, ClockCycles, RisingEdge, FallingEdge, ReadOnly,with_timeout

TAG_MASK_COUNTER = 0xFFFFFFFF

async def reset(rst,clk):
    """ Helper function to issue a reset signal to our module """
    rst.value = 1
    await ClockCycles(clk,3)
    rst.value = 0
    await ClockCycles(clk,2)

def reverse_bits(x: int, len: int):
    out = 0 
    for _ in range(len):
        out *= 2
        out += (x % 2)
        x //= 2
    return out 

def multiply_gfield(X: int, Y: int, R: int, size: int) -> int:
    """
    X and Y are polynomials represented big endian.
    So 1101 is x^3 + x^2 + 1.
    This is flipped from the sv representation.
    """
    p = 0 
    a = X
    b = Y
    # use wikipedia algorithm
    # https://en.wikipedia.org/wiki/Finite_field_arithmetic#Multiplication
    for i in range(128):
        b_lsb = b % 2
        b //= 2
        if b_lsb:
            p ^= a
        carry = reverse_bits(a, size) % 2
        # shift left by 1, drop the overflow, feed in a 0
        a = reverse_bits(reverse_bits(a, size) >> 1, size)
        if carry:
            a ^= R
    return p

# data is little endian, secret is big endian. output is big endian.
def ghash(data: list[int], secret: int) -> int:
    R = 0b1000_0111
    out = 0
    for d in data:
        block = reverse_bits(d, 128)
        out = multiply_gfield(out ^ block, secret, R, 128)
    return out

# AES works on a 16-byte block in 4x4:
# b0  b4  b8   b12
# b1  b5  b9   b13
# b2  b6  b10  b14
# b3  b7  b11  b15
# USE BIG ENDIAN!! b0 is 127:120
# b0 is the top byte of the 128-bit int (bits 127:120)!!
# everything in GF(2^8)


def xtime(b: int) -> int:
    """x2 operation; if overflow, reduce by x^8 + x^4 + x^3 + x + 1 (0x11b)."""
    b <<= 1
    if b & 0x100:
        b ^= 0x11b
    return b


def gf8_mul(a: int, b: int) -> int:
    """Arbitrary multiplication of two bytes"""
    out = 0
    while b:
        if b & 1:
            out ^= a
        a = xtime(a)
        b >>= 1
    return out


def make_sbox() -> list[int]:
    """Fuck it just brute force the inverses; This dies by lookup table in the FPGA"""
    sbox = []
    for x in range(256):
        inv = 0
        for y in range(1, 256):
            if gf8_mul(x, y) == 1:
                inv = y
                break
        # affine transform. rotl(inv, 0) ^ rotl(inv, 1) ^ rotl(inv, 2) ^ rotl(inv, 3) ^ rotl(inv, 4) ^ 0x63
        out = 0x63
        for shift in range(5):
            out ^= ((inv << shift) | (inv >> (8 - shift))) & 0xff
        sbox.append(out)
    return sbox


SBOX = make_sbox()


def to_grid(x: int) -> list[list[int]]:
    b = x.to_bytes(16, 'big')
    return [[b[row + 4 * col] for col in range(4)] for row in range(4)]


def from_grid(grid: list[list[int]]) -> int:
    return int.from_bytes(bytes(grid[row][col] for col in range(4) for row in range(4)), 'big')


def sub_bytes(grid):
    return [[SBOX[b] for b in row] for row in grid]


# Replicating part of RCR from 6.106 again :)
def shift_rows(grid):
    return [row[r:] + row[:r] for r, row in enumerate(grid)]


MIX_MATRIX = [
    [2, 3, 1, 1],
    [1, 2, 3, 1],
    [1, 1, 2, 3],
    [3, 1, 1, 2],
]


def mix_columns(grid):
    """Multiply each column by MIX_MATRIX"""
    out = [[0] * 4 for _ in range(4)]
    for col in range(4):
        for row in range(4):
            for k in range(4):
                out[row][col] ^= gf8_mul(MIX_MATRIX[row][k], grid[k][col])
    return out


def add_round_key(grid, key_grid):
    """XOR the round key in."""
    return [[grid[row][col] ^ key_grid[row][col] for col in range(4)] for row in range(4)]


def expand_key(key: int) -> list[int]:
    """
    generate all 11 round keys. Start with the key itself, but transposed.

    [[k00, k10, k20, k30],
     [k01, k11, k21, k31],
     [k02, k12, k22, k32],
     [k03, k13, k23, k33]]

    and then you need to start by xoring first element
     [S(k13) ^ rcon, S(k23), S(k33), S(k03)]
    And then basically doing prefix sum operation element-wise down.
    """
    round_keys = [key]
    rcon = 0x01
    for _ in range(10):
        prev = round_keys[-1].to_bytes(16, 'big')
        # turn into matrix (THIS IS TRANSPOSE OF WHAT WE USUALLY DO!!)
        prev_words = [list(prev[4 * i:4 * i + 4]) for i in range(4)]

        # look at last row
        last = prev_words[3]
        t = [SBOX[b] for b in last[1:] + last[:1]]
        t[0] ^= rcon
        rcon = xtime(rcon)

        words = []
        for i in range(4):
            words.append([p ^ q for p, q in zip(prev_words[i], t)])
            t = words[-1]
        round_keys.append(int.from_bytes(bytes(sum(words, [])), 'big'))
    return round_keys


def aes128_encrypt(key: int, block: int) -> int:
    """Encrypt one 128-bit block with a 128-bit key."""
    round_keys = [to_grid(k) for k in expand_key(key)]

    state = add_round_key(to_grid(block), round_keys[0])
    for rnd in range(1, 10):
        state = sub_bytes(state)
        state = shift_rows(state)
        state = mix_columns(state)
        state = add_round_key(state, round_keys[rnd])

    # the last round is the same, minus mix_columns
    state = sub_bytes(state)
    state = shift_rows(state)
    state = add_round_key(state, round_keys[10])
    return from_grid(state)


def aes_ctr(key: int, nonce: int, counter: int, data: int) -> int:
    # xor the aes result with the actual data
    return aes128_encrypt(key, (nonce << 32) | counter) ^ data

def full_aes(secret, blocks, nonce) -> list[int]:
    # same bit flip as test_ghash, because we need to reverse everything!
    encrypted_blocks = [nonce << 32]
    for i, block in enumerate(blocks):
        # i starts at 0, as expected under our version of the protocol
        # the mask is the aes output for the nonce with the reserved counter.
        f_block = aes_ctr(secret, nonce, i, block)
        encrypted_blocks.append(f_block)

    ghash_key = reverse_bits(aes128_encrypt(secret, 0), 128)
    ghash_mask = aes_ctr(secret, nonce, TAG_MASK_COUNTER, 0)
    ghash_block = reverse_bits(ghash(encrypted_blocks, ghash_key), 128) ^ ghash_mask
    encrypted_blocks.append(ghash_block)
    return encrypted_blocks

def make_rcon() -> list[int]:
    """The 10 round constants; just geometric sequence from 1"""
    rcon = [0x01]
    for _ in range(9):
        rcon.append(xtime(rcon[-1]))
    return rcon


def print_verilog_tables():
    """print RCON and SBOX for crypto_common.sv."""
    print(f"RCON: {''.join(f'{b:02x}' for b in make_rcon())}")
    sbox_hex = ''.join(f'{b:02x}' for b in SBOX)
    print("SBOX:")
    print(",\n".join(f"256'h{sbox_hex[i:i + 64]}" for i in range(0, len(sbox_hex), 64)))


def test_meta_tests():
    assert reverse_bits(0b0101, 5) == 0b10100
    assert reverse_bits(0b1100, 4) == 0b0011
    assert multiply_gfield(0x57, 0x83, 0b1_1011, 8) == 0xc1

if __name__ == '__main__':
    test_meta_tests()
    print_verilog_tables()
