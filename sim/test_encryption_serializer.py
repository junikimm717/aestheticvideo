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
from random import getrandbits
from utils import reset, reverse_bits


test_file = os.path.basename(__file__).replace(".py","")

@cocotb.test()
async def test_encryption_serializer(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())

    # should correctly output on a NFFFG sequence 
    # and apply backpressure
    # and halt if downstream is not ready

    await reset(dut.rst, dut.clk)

    dut.up_valid.value = 1
    dut.down_ready.value = 1
    dut.up_fin.value = 0x10
    dut.up_tlast.value = 1
    dut.up_ghash.value = 0xDEADBEEF
    dut.up_nonce.value = 0x1234
    dut.up_counter.value = 0

    await ClockCycles(dut.clk, 1)
    dut.up_fin.value = 0x20
    dut.up_tlast.value = 0
    dut.up_counter.value = 1
    await ReadOnly()
    assert dut.ready.value == 0
    assert dut.data.value == 0x1234 << 32
    assert dut.tlast.value == 0
    assert dut.valid.value == 1
    assert dut.is_hash.value == 0

    await ClockCycles(dut.clk, 1)
    await ReadOnly()
    assert dut.ready.value == 1
    assert dut.data.value == 0x10
    assert dut.tlast.value == 1
    assert dut.valid.value == 1
    assert dut.is_hash.value == 0

    await ClockCycles(dut.clk, 1)
    dut.up_fin.value = 0x30
    dut.up_tlast.value = 1
    dut.up_counter.value = 2
    await ReadOnly()
    assert dut.ready.value == 1
    assert dut.data.value == 0x20
    assert dut.tlast.value == 0
    assert dut.valid.value == 1
    assert dut.is_hash.value == 0

    # if downstream is not ready, we stall
    await ClockCycles(dut.clk, 1)
    dut.up_fin.value = 0x40
    dut.up_tlast.value = 0
    dut.up_counter.value = 3
    dut.down_ready.value = 0
    await ReadOnly()
    assert dut.ready.value == 0
    assert dut.data.value == 0x30
    assert dut.tlast.value == 1
    assert dut.valid.value == 1
    assert dut.is_hash.value == 0

    await ClockCycles(dut.clk, 1)
    dut.down_ready.value = 1
    dut.up_valid.value = 0
    await ReadOnly()
    assert dut.ready.value == 1
    assert dut.data.value == 0x30
    assert dut.tlast.value == 1
    assert dut.valid.value == 1
    assert dut.is_hash.value == 0

    # don't take in invalid data
    await ClockCycles(dut.clk, 1)
    dut.up_valid.value = 1
    await ReadOnly()

    # don't take in invalid data
    await ClockCycles(dut.clk, 1)
    dut.up_fin.value = 0x50
    dut.up_tlast.value = 1
    dut.up_counter.value = 4
    dut.up_valid.value = 1
    await ReadOnly()
    assert dut.ready.value == 1
    assert dut.data.value == 0x40
    assert dut.tlast.value == 0
    assert dut.valid.value == 1
    assert dut.is_hash.value == 0

    await ClockCycles(dut.clk, 1)
    dut.up_fin.value = 0x10
    dut.up_tlast.value = 0
    dut.up_counter.value = 0
    dut.up_valid.value = 1
    await ReadOnly()
    assert dut.ready.value == 0
    assert dut.data.value == 0x50
    assert dut.tlast.value == 1
    assert dut.valid.value == 1
    assert dut.is_hash.value == 0

    await ClockCycles(dut.clk, 1)
    await ReadOnly()
    assert dut.ready.value == 1
    assert dut.data.value == 0xDEADBEEF
    assert dut.tlast.value == 0
    assert dut.valid.value == 1
    assert dut.is_hash.value == 1


    # second round!
    await ClockCycles(dut.clk, 1)
    dut.up_fin.value = 0x20
    dut.up_tlast.value = 1
    dut.up_counter.value = 1
    await ReadOnly()
    assert dut.ready.value == 0
    assert dut.data.value == 0x1234 << 32
    assert dut.tlast.value == 0
    assert dut.valid.value == 1
    assert dut.is_hash.value == 0

    await ClockCycles(dut.clk, 1)
    await ReadOnly()
    assert dut.ready.value == 1
    assert dut.data.value == 0x10
    assert dut.tlast.value == 0
    assert dut.valid.value == 1
    assert dut.is_hash.value == 0

    await ClockCycles(dut.clk, 1)
    dut.up_fin.value = 0x30
    dut.up_tlast.value = 0
    dut.up_counter.value = 2
    await ReadOnly()
    assert dut.ready.value == 1
    assert dut.data.value == 0x20
    assert dut.tlast.value == 1
    assert dut.valid.value == 1
    assert dut.is_hash.value == 0

    # if downstream is not ready, we stall
    await ClockCycles(dut.clk, 1)
    dut.up_fin.value = 0x40
    dut.up_tlast.value = 1
    dut.up_counter.value = 3
    dut.down_ready.value = 0
    await ReadOnly()
    assert dut.ready.value == 0
    assert dut.data.value == 0x30
    assert dut.tlast.value == 0
    assert dut.valid.value == 1
    assert dut.is_hash.value == 0

    await ClockCycles(dut.clk, 1)
    dut.down_ready.value = 1
    dut.up_valid.value = 0
    await ReadOnly()
    assert dut.ready.value == 1
    assert dut.data.value == 0x30
    assert dut.tlast.value == 0
    assert dut.valid.value == 1
    assert dut.is_hash.value == 0

    # don't take in invalid data
    await ClockCycles(dut.clk, 1)
    dut.up_valid.value = 1
    await ReadOnly()

    # don't take in invalid data
    await ClockCycles(dut.clk, 1)
    dut.up_fin.value = 0x50
    dut.up_tlast.value = 0
    dut.up_counter.value = 4
    dut.up_valid.value = 1
    await ReadOnly()
    assert dut.ready.value == 1
    assert dut.data.value == 0x40
    assert dut.tlast.value == 1
    assert dut.valid.value == 1
    assert dut.is_hash.value == 0

    await ClockCycles(dut.clk, 1)
    dut.up_fin.value = 0x00
    dut.up_tlast.value = 0
    dut.up_counter.value = 0
    dut.up_valid.value = 1
    await ReadOnly()
    assert dut.ready.value == 0
    assert dut.data.value == 0x50
    assert dut.tlast.value == 0
    assert dut.valid.value == 1
    assert dut.is_hash.value == 0

    await ClockCycles(dut.clk, 1)
    await ReadOnly()
    assert dut.ready.value == 1
    assert dut.data.value == 0xDEADBEEF
    assert dut.tlast.value == 0
    assert dut.valid.value == 1
    assert dut.is_hash.value == 1

    await ClockCycles(dut.clk, 1)
    await ReadOnly()
    assert dut.ready.value == 0
    assert dut.valid.value == 1


def test_runner():
    """Simulate the counter using the Python runner."""
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [proj_path / "hdl" / "constants.sv", proj_path / "hdl" / "encryptor.sv"]
    build_test_args = ["-Wall"]
    parameters = {'NUM_F_BLOCKS': 5} 
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "encryption_serializer"
    runner = get_runner(sim)
    runner.build(
        sources=sources,
        hdl_toplevel=hdl_toplevel,
        always=True,
        build_args=build_test_args,
        parameters=parameters,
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
    test_runner()
