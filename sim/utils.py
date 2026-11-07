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

assert reverse_bits(0b0101, 5) == 0b10100
assert reverse_bits(0b1100, 4) == 0b0011

def multiply_gfield(X: int, Y: int) -> int:
    R = 0b1110_0001 << 120
    Z = 0 
    V = Y
    x_rev = reverse_bits(X, 128)
    for i in range(128):
        X_lsb = X // 2
        X >>= 1

def ghash(data: list[bytes], secret: bytes):

    pass
