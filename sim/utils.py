from cocotb.triggers import Timer, ClockCycles, RisingEdge, FallingEdge, ReadOnly,with_timeout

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

def meta_tests():
    assert reverse_bits(0b0101, 5) == 0b10100
    assert reverse_bits(0b1100, 4) == 0b0011
    assert multiply_gfield(0x57, 0x83, 0b1_1011, 8) == 0xc1

if __name__ == '__main__':
    meta_tests()
