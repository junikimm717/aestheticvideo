import cocotb
import os
import random
import sys
from math import log
import logging
from pathlib import Path
from cocotb.clock import Clock
from cocotb.triggers import Timer, ClockCycles, RisingEdge, FallingEdge, ReadOnly,with_timeout
from cocotb.utils import get_sim_time as gst
from cocotb_tools.runner import get_runner
test_file = os.path.basename(__file__).replace(".py","")


def vt_encode(data, data_width=26, num_parity_bits=5):
    total_width = data_width + num_parity_bits
    output_bits = [0 for _ in range(total_width)]
    cur = 0
    sum = 0
    for i in range(total_width):
        if ((i+1)&i) != 0:
            output_bits[i] = (data >> cur) & 1
            if output_bits[i]:
                sum += (i + 1)
                sum %= (1 << num_parity_bits)
            cur = cur + 1

    sum_complement = (1 << num_parity_bits) - 1 - sum

    for i in range(num_parity_bits):
        output_bits[(1 << i) - 1] = 1 if ((sum_complement & (1 << i)) > 0) else 0

    output = 0
    for i in range(total_width):
        output += output_bits[i] * (1 << i)
    return output

def vt_block_encode(data, num_blocks=26, block_size=5, num_parity_bits=5):
    strides_bits = [[0 for _ in range(num_blocks)] for _ in range(block_size)]
    for i in range(block_size):
        for j in range(num_blocks):
            strides_bits[i][j] = (data & (1 << (i + j * block_size))) >> (i + j * block_size)

    strides = [0 for _ in range(block_size)]
    for i in range(block_size):
        for j in range(num_blocks):
            if strides_bits[i][j]:
                strides[i] += (1 << j)

    strides_out = [
        vt_encode(s, data_width=num_blocks, num_parity_bits=num_parity_bits)
        for s in strides
    ]

    strides_out_bits = [[0 for _ in range(num_blocks + num_parity_bits)] for _ in range(block_size)]
    for i in range(block_size):
        for j in range(num_blocks + num_parity_bits):
            strides_out_bits[i][j] = (strides_out[i] & (1 << j)) >> j

    output = 0
    for i in range(block_size):
        for j in range(num_blocks + num_parity_bits):
            if strides_out_bits[i][j]:
                output += (1 << (i + j * block_size))

    return output

def randomBinary(d):
    # returns random positive integer
    # with d digits in binary
    return random.randint(0, (1 << d)-1)


@cocotb.test()
async def test_a(dut):

    NUM_BLOCKS = int(dut.NUM_BLOCKS.value)
    BLOCK_SIZE = int(dut.BLOCK_SIZE.value)
    NUM_PARITY_BITS = int(dut.NUM_PARITY_BITS.value)

    dut._log.info("Starting...")
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut._log.info("Holding reset...")
    dut.rst.value = 1
    await ClockCycles(dut.clk, 3)
    await  FallingEdge(dut.clk)
    dut.rst.value = 0
    

    for _ in range(100):
        n = randomBinary(NUM_BLOCKS*BLOCK_SIZE)
        encoded = vt_block_encode(n, NUM_BLOCKS, BLOCK_SIZE, NUM_PARITY_BITS)

        # delete a random block, or none at all
        err = random.randint(-1, NUM_BLOCKS+NUM_PARITY_BITS-1)
        if (err != -1):
            encoded = (encoded & ((1 << (err * BLOCK_SIZE)) - 1)) \
                        + (((encoded >> ((err + 1) * BLOCK_SIZE)) & ((1 << ((NUM_BLOCKS+NUM_PARITY_BITS-1-err) * BLOCK_SIZE)) - 1)) << (err * BLOCK_SIZE))

        dut.up_valid.value = 1
        dut.down_ready.value = 1
        dut.data_in.value = encoded
        await ClockCycles(dut.clk, 1)
        assert dut.data_out.value == n



    

def test_vt_block_decode():
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [proj_path / "hdl" / "vt_ecc.sv"]
    build_test_args = ["-Wall"]
    parameters = [
        {'NUM_BLOCKS': 26, "BLOCK_SIZE": 5, 'NUM_PARITY_BITS': 5},
        {'NUM_BLOCKS': 26, "BLOCK_SIZE": 2, 'NUM_PARITY_BITS': 5},
        {'NUM_BLOCKS': 129, "BLOCK_SIZE": 5, 'NUM_PARITY_BITS': 8},
        {'NUM_BLOCKS': 129, "BLOCK_SIZE": 2, 'NUM_PARITY_BITS': 8},
        {'NUM_BLOCKS': 8, "BLOCK_SIZE": 5, 'NUM_PARITY_BITS': 4},
        {'NUM_BLOCKS': 8, "BLOCK_SIZE": 2, 'NUM_PARITY_BITS': 4},
    ]
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "vt_block_decode"
    for p in parameters:
        runner = get_runner(sim)
        runner.build(
            sources=sources,
            hdl_toplevel=hdl_toplevel,
            always=True,
            build_args=build_test_args,
            parameters=p,
            timescale = ('1ns','1ps'),
            waves=True
        )
        run_test_args = []
        runner.test(
            hdl_toplevel=hdl_toplevel,
            test_module=test_file,
            test_args=run_test_args,
            waves=True
        )

if __name__ == "__main__":
    test_vt_block_decode()
