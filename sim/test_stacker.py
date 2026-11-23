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

FRAMES = 5
FRAME_LEN = 4 * 8

async def reset(dut):
    dut.pixel_tvalid.value = 0
    dut.pixel_tdata.value = 0
    dut.pixel_tlast.value = 0
    dut.chunk_tready.value = 1
    dut.rst.value = 1
    await ClockCycles(dut.clk, 3)
    dut.rst.value = 0


async def step(dut, expected):
    await ClockCycles(dut.clk, 1)
    if expected is None:
        assert dut.chunk_tvalid.value == 0
    else:
        assert dut.chunk_tvalid.value == 1
        assert dut.chunk_tdata.value == expected[0]
        assert dut.chunk_tlast.value == expected[1]


@cocotb.test()
async def test_stacker(dut):
    cocotb.start_soon(Clock(dut.clk, 5, unit="ns").start())
    await reset(dut)

    chunk = 0
    chunk_last = 0
    expected = None
    for i in range(FRAMES * FRAME_LEN):
        # idle for a bit, nothing new should come out.
        for _ in range(i % 3):
            dut.pixel_tvalid.value = 0
            await step(dut, expected)
            expected = None

        pixel = getrandbits(16)
        last = int(i % FRAME_LEN == FRAME_LEN - 1)
        chunk |= pixel << (16 * (i % 8))
        chunk_last |= last
        dut.pixel_tvalid.value = 1
        dut.pixel_tdata.value = pixel
        dut.pixel_tlast.value = last
        await step(dut, expected)
        expected = None
        # every 8th pixel finishes a chunk, and its tlast should come RIGHT then.
        if i % 8 == 7:
            expected = (chunk, chunk_last)
            chunk = 0
            chunk_last = 0
    dut.pixel_tvalid.value = 0
    await step(dut, expected)


def test_stacker_runner():
    """Simulate stacker using the Python runner."""
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [
        proj_path / "hdl" / "stacker.sv",
    ]
    build_test_args = ["-Wall"]
    parameters = {}
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "stacker"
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
    test_stacker_runner()
