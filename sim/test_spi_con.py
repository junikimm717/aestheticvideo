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

def split(n, k, m): 
    # returns list of numbers,
    # formed by splitting n's digits in binary
    # into m pieces of length k
    # LSB first

    return [(n >> (k * i)) & ((1 << k) - 1) for i in range(m)]

def randomBinary(d):
    # returns random positive integer
    # with d digits in binary
    return random.randint(0, (1 << d)-1)




@cocotb.test()
async def test_a(dut):
    """cocotb test for the SPI module"""

    DATA_WIDTH = int(dut.DATA_WIDTH.value)
    NUM_COPI_WIRES = int(dut.NUM_COPI_WIRES.value)
    TOTAL_TRANSACTIONS = int(dut.TOTAL_TRANSACTIONS.value)
    CS_SETUP = int(dut.CS_SETUP.value)
    CS_HOLD = int(dut.CS_HOLD.value)

    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())

    for _ in range(10):
        DATA_CYCLES = random.randint(1, 8)
        dut._log.info("Starting...")
        
        dut._log.info("Holding reset...")
        dut.data_clk_period.value = max(DATA_CYCLES - 1, 0)
        dut.rst.value = 1
        dut.data_in_valid.value = 0
        n = randomBinary(DATA_WIDTH)
        chunks = split(n, NUM_COPI_WIRES, TOTAL_TRANSACTIONS)
        
        dut.data_in.value = n
        dut.receiver_ready.value = 1
        await ClockCycles(dut.clk, 3)
        await  FallingEdge(dut.clk)
        dut.rst.value = 0
        await ClockCycles(dut.clk, 3)
        await  FallingEdge(dut.clk)
        # spam a bunch of words
        for word in range(4):
            n = randomBinary(DATA_WIDTH)
            chunks = split(n, NUM_COPI_WIRES, TOTAL_TRANSACTIONS)
            assert dut.ready.value == 1

            dut._log.info("Setting data_in_valid")
            dut.data_in.value = n
            dut.data_in_valid.value = 1
            await ClockCycles(dut.clk, 1,rising=False)
            dut.data_in.value = randomBinary(DATA_WIDTH) # change data in, shouldn't affect anything

            assert dut.num_transactions.value == 0
            assert dut.is_transmitting.value == 1
            assert dut.cs.value == 0
            assert dut.ready.value == 0
            assert dut.dclk.value == 0
            assert dut.copi.value == chunks[0]

            await ClockCycles(dut.clk, DATA_CYCLES,rising=False)
            for i in range(1, TOTAL_TRANSACTIONS + 1):
                dut.data_in.value = randomBinary(DATA_WIDTH) # change data in, shouldn't affect anything
                assert dut.num_transactions.value == i
                assert dut.is_transmitting.value == 1
                assert dut.cs.value == 0
                assert dut.ready.value == 0
                assert dut.dclk.value == 1
                assert dut.copi.value == chunks[i-1]
                if i < TOTAL_TRANSACTIONS:
                    await ClockCycles(dut.clk, 2*DATA_CYCLES,rising=False)

            dut.data_in_valid.value = 0 # set data_in_valid back to 0
            # done
            await ClockCycles(dut.clk, DATA_CYCLES,rising=False)

            for _ in range(CS_HOLD):
                assert dut.is_transmitting.value == 0
                assert dut.cs.value == 0
                assert dut.dclk.value == 0
                assert dut.ready.value == 0
                await ClockCycles(dut.clk, 1, rising=False)

            for _ in range(CS_SETUP):
                assert dut.cs.value == 1
                assert dut.ready.value == 0
                await ClockCycles(dut.clk, 1, rising=False)

            assert dut.cs.value == 1
            assert dut.ready.value == 1

        dut.data_in_valid.value = 1
        dut.receiver_ready.value = 0 # nothing should start
        dut.data_in.value = (1 << DATA_WIDTH) - 1
        for _ in range(100):
            await ClockCycles(dut.clk, 1,rising=False)
            assert dut.ready.value == 0
            assert dut.is_transmitting.value == 0
            assert dut.cs.value == 1
            assert dut.copi.value == chunks[-1]
            await ClockCycles(dut.clk, 1,rising=False)

        dut.receiver_ready.value = 1 # now it should start transmitting all 1s
        await ClockCycles(dut.clk, 2*DATA_CYCLES,rising=False)
        assert dut.is_transmitting.value == 1
        assert dut.cs.value == 0
        assert dut.ready.value == 0
        assert dut.copi.value == (1 << NUM_COPI_WIRES) - 1



    

def test_spi_con_runner():
    """Simulate the counter using the Python runner."""
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [proj_path / "hdl" / "spi.sv"]
    build_test_args = ["-Wall"]
    parameters = [
        {'DATA_WIDTH': 20, 'NUM_COPI_WIRES':5},
        {'DATA_WIDTH': 20, 'NUM_COPI_WIRES':5},
        {'DATA_WIDTH': 271, 'NUM_COPI_WIRES':7}
    ]
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "spi_con"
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
    test_spi_con_runner()
