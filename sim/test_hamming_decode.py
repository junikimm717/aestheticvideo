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


def hamming_encode(data, data_width=129, num_parity_bits=8):
    total_width = data_width + num_parity_bits
    output_bits = [0 for _ in range(total_width)]
    cur = 0
    for i in range(total_width):
        if ((i+1)&i) != 0:
            output_bits[i] = (data >> cur) & 1
            cur = cur + 1

    for i in range(num_parity_bits):
        pos = (1 << i) - 1
        for j in range(total_width):
            if ((j+1)&j) != 0 and (((j+1)>>i)&1) == 1:
                output_bits[pos] ^= output_bits[j]

    output = 0
    for i in range(total_width):
        output += output_bits[i] * (1 << i)
    return output

def randomBinary(d):
    # returns random positive integer
    # with d digits in binary
    return random.randint(0, (1 << d)-1)


@cocotb.test()
async def test_a(dut):
    """cocotb test for the SPI module"""

    DATA_WIDTH = int(dut.DATA_WIDTH.value)
    NUM_PARITY_BITS = int(dut.NUM_PARITY_BITS.value)

    dut._log.info("Starting...")
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut._log.info("Holding reset...")
    dut.rst.value = 1
    await ClockCycles(dut.clk, 3)
    await  FallingEdge(dut.clk)
    dut.rst.value = 0
    

    for _ in range(100):
        n = randomBinary(DATA_WIDTH)
        encoded = hamming_encode(n, DATA_WIDTH, NUM_PARITY_BITS)
        # flip a random bit, or none at all
        err = random.randint(-1, DATA_WIDTH+NUM_PARITY_BITS-1)
        if (err != -1):
            encoded ^= (1 << err)

        dut.up_valid.value = 1
        dut.down_ready.value = 1
        dut.data_in.value = encoded
        await ClockCycles(dut.clk, 1)
        assert dut.data_out.value == n



    

def test_hamming_decode_runner():
    """Simulate the counter using the Python runner."""
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [proj_path / "hdl" / "ecc.sv"]
    build_test_args = ["-Wall"]
    parameters = [
        {'DATA_WIDTH': 129, 'NUM_PARITY_BITS': 8},
        {'DATA_WIDTH': 1000, 'NUM_PARITY_BITS': 10},
        {'DATA_WIDTH': 8, 'NUM_PARITY_BITS': 4}
    ]
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "hamming_decode"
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
    test_hamming_decode_runner()
