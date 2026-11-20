import cocotb
import os
import random
import sys
import random
from pathlib import Path
from cocotb.clock import Clock
from cocotb.triggers import (
    Timer,
    ClockCycles,
    RisingEdge,
    FallingEdge,
    ReadOnly,
    with_timeout,
)
from cocotb.utils import get_sim_time as gst
from cocotb_tools.runner import get_runner
from random import getrandbits
from utils import reset, aes128_encrypt, full_aes


test_file = os.path.basename(__file__).replace(".py", "")
NUM_F_BLOCKS = 7

async def send_data(dut):
    pass

async def record_output(dut):
    pass

def sample(dut):
    return (
        dut.data_out.value, 
        dut.out_is_G_block.value, 
        dut.out_ghash_correct.value, 
        dut.tlast.value
    )

@cocotb.test()
async def test_stager(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())

    await ClockCycles(dut.clk, 100)

def test_runner():
    """Simulate the encryptor using the Python runner."""
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [
        proj_path / "hdl" / "constants.sv",
        proj_path / "hdl" / "command_fifo.sv",
        proj_path / "hdl" / "utils.sv",
        proj_path / "hdl" / "evt_counter.sv",
        proj_path / "hdl" / "crypto_common.sv",
        proj_path / "hdl" / "decryptor.sv",
        proj_path / "hdl" / "xilinx_true_dual_port_read_first_2_clock_ram.v",
    ]
    build_test_args = ["-Wall"]
    parameters = {"NUM_F_BLOCKS": NUM_F_BLOCKS}
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "decryptor_stager"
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
    test_runner()
