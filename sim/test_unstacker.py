import cocotb
import os
import sys
from pathlib import Path
from random import getrandbits
from cocotb.clock import Clock
from cocotb.triggers import Timer, ClockCycles, RisingEdge, FallingEdge, ReadOnly
from cocotb.utils import get_sim_time as gst
from cocotb_tools.runner import get_runner

test_file = os.path.basename(__file__).replace(".py", "")

async def reset(dut):
    dut.chunk_tvalid.value = 0
    dut.chunk_tdata.value = 0
    dut.chunk_tlast.value = 0
    dut.pixel_tready.value = 0
    dut.rst.value = 1
    await ClockCycles(dut.clk, 3)
    dut.rst.value = 0


def word(chunk, k):
    return (chunk >> (16 * k)) & 0xFFFF


@cocotb.test()
async def test_unstacker(dut):
    cocotb.start_soon(Clock(dut.clk, 5, unit="ns").start())
    await reset(dut)

    chunks = [getrandbits(128) for _ in range(7)]
    lasts = [0, 0, 0, 1, 0, 1, 1]

    # nothing in yet, so it should be asking for a chunk.
    dut.chunk_tvalid.value = 1
    dut.chunk_tdata.value = chunks[0]
    dut.chunk_tlast.value = lasts[0]
    dut.pixel_tready.value = 1
    await ClockCycles(dut.clk, 1)
    assert dut.chunk_tready.value == 1
    assert dut.pixel_tvalid.value == 0

    # next chunk always waiting, so pixels should stream out back to back.
    for c in range(4):
        dut.chunk_tdata.value = chunks[c + 1]
        dut.chunk_tlast.value = lasts[c + 1]
        for k in range(8):
            await ClockCycles(dut.clk, 1)
            assert dut.pixel_tvalid.value == 1
            assert dut.pixel_tdata.value == word(chunks[c], k)
            assert dut.pixel_tlast.value == int(lasts[c] and k == 7)
            assert dut.chunk_tready.value == (k == 7)

    # reader stalls before every pixel, the same pixel should be held and no chunk taken.
    dut.chunk_tdata.value = chunks[5]
    dut.chunk_tlast.value = lasts[5]
    for k in range(8):
        dut.pixel_tready.value = 0
        for _ in range(2):
            await ClockCycles(dut.clk, 1)
            assert dut.pixel_tvalid.value == 1
            assert dut.pixel_tdata.value == word(chunks[4], k)
            assert dut.chunk_tready.value == 0
        dut.pixel_tready.value = 1
        await ClockCycles(dut.clk, 1)
        assert dut.pixel_tdata.value == word(chunks[4], k)
        assert dut.pixel_tlast.value == int(lasts[4] and k == 7)
        assert dut.chunk_tready.value == (k == 7)

    # no chunk waiting this time.
    dut.chunk_tvalid.value = 0
    for k in range(8):
        await ClockCycles(dut.clk, 1)
        assert dut.pixel_tvalid.value == 1
        assert dut.pixel_tdata.value == word(chunks[5], k)
        assert dut.pixel_tlast.value == int(lasts[5] and k == 7)

    # now it should run dry and ask for one.
    for _ in range(3):
        await ClockCycles(dut.clk, 1)
        assert dut.pixel_tvalid.value == 0
        assert dut.chunk_tready.value == 1

    # and pick back up once one shows up.
    dut.chunk_tvalid.value = 1
    dut.chunk_tdata.value = chunks[6]
    dut.chunk_tlast.value = lasts[6]
    await ClockCycles(dut.clk, 1)
    dut.chunk_tvalid.value = 0
    for k in range(8):
        await ClockCycles(dut.clk, 1)
        assert dut.pixel_tvalid.value == 1
        assert dut.pixel_tdata.value == word(chunks[6], k)
        assert dut.pixel_tlast.value == int(lasts[6] and k == 7)
    await ClockCycles(dut.clk, 1)
    assert dut.pixel_tvalid.value == 0


def test_unstacker_runner():
    """Simulate unstacker using the Python runner."""
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [
        proj_path / "hdl" / "unstacker.sv",
    ]
    build_test_args = ["-Wall"]
    parameters = {}
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "unstacker"
    runner = get_runner(sim)
    runner.build(
        sources=sources,
        hdl_toplevel=hdl_toplevel,
        always=True,
        build_args=build_test_args,
        parameters=parameters,
        timescale=("1ns", "1ps"),
        waves=True,
    )
    run_test_args = []
    runner.test(
        hdl_toplevel=hdl_toplevel,
        test_module=test_file,
        test_args=run_test_args,
        waves=True,
    )


if __name__ == "__main__":
    test_unstacker_runner()
