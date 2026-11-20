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
FALLBACK = 0xf81f_f81f_f81f_f81f_f81f_f81f_f81f_f81f;

def drive(dut, data, tlast, is_G, ghash_correct):
    dut.up_data.value = data
    dut.up_tlast.value = tlast
    dut.up_is_G_block.value = is_G
    dut.up_ghash_correct.value = ghash_correct

def make_segment():
    data = [getrandbits(128) for _ in range(NUM_F_BLOCKS)]
    tlasts = [random.randint(0, 1) for _ in range(NUM_F_BLOCKS)]
    is_correct = random.randint(0, 1)
    return data, tlasts, is_correct

class StagerHarness:

    def __init__(self, n_segments: int) -> None:
        self.n_segments = n_segments
        self.segments = [make_segment() for i in range(n_segments)]
        self.queue = [] # data, tlast, is_g, correct
        for s in self.segments:
            for d, tlast in zip(s[0], s[1]): # data, tlasts
                self.queue.append((d, tlast, 0, random.randint(0, 1)))
            self.queue.append((getrandbits(128), random.randint(0, 1), 1, s[2]))
        self.cur_idx = 0
        self.up_valid = 1
        self.down_ready = 1
        self.samples = []

    def on_rising_edge(self, dut) -> bool:
        if self.cur_idx >= len(self.queue):
            dut.up_valid.value = 0
            return True
        d, tlast, is_G, correct = self.queue[self.cur_idx]
        drive(dut, d, tlast, is_G, correct)
        dut.up_valid.value = self.up_valid
        dut.down_ready.value = self.down_ready
        if self.up_valid and (dut.ready.value == 1):
            self.cur_idx += 1 # handshake!

        return False

    def sample(self, dut):
        if (dut.valid.value == 1) and self.down_ready:
            # handshake!
            dout = dut.data_out.value
            tlast = dut.tlast.value
            self.samples.append((dout, tlast))

    def check(self):
        sample_idx = 0
        assert len(self.samples) == self.n_segments * NUM_F_BLOCKS
        print(len(self.samples))
        for s in self.segments:
            if s[2]: 
                for d, tlast in zip(s[0], s[1]): # data, tlasts
                    dout, tout = self.samples[sample_idx]
                    assert d == dout
                    assert tlast == tout
                    sample_idx += 1
            else:
                for d, tlast in zip(s[0], s[1]): # data, tlasts
                    dout, tout = self.samples[sample_idx]
                    assert dout == FALLBACK
                    assert tlast == tout
                    sample_idx += 1

@cocotb.test()
async def test_stager(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())

    # basic test
    await reset(dut.rst, dut.clk)
    harness = StagerHarness(10)

    finished = False
    for i in range(1000):
        done = harness.on_rising_edge(dut)
        if done: finished = True
        await ReadOnly()
        harness.sample(dut)
        await ClockCycles(dut.clk, 1)

    assert finished, "Stalled for too long"

    harness.check()
    await ClockCycles(dut.clk, 3)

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
