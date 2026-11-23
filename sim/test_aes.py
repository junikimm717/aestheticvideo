import cocotb
import os
import sys
from pathlib import Path
from random import getrandbits
from cocotb.clock import Clock
from cocotb.triggers import Timer, ClockCycles, RisingEdge, FallingEdge, ReadOnly
from cocotb.utils import get_sim_time as gst
from cocotb_tools.runner import get_runner
from utils import reset, aes128_encrypt, aes_ctr

test_file = os.path.basename(__file__).replace(".py", "")

# Must be exactly the same as the verilog!!
AES_DELAY = 11

# official test case 1 https://csrc.nist.gov/files/pubs/fips/197/final/docs/fips-197.pdf#page=37
# official test case 2 https://csrc.nist.gov/files/pubs/fips/197/final/docs/fips-197.pdf#page=40
AES_VECTORS = [
    (0x2b7e151628aed2a6abf7158809cf4f3c, 0x3243f6a8885a308d313198a2e0370734, 0x3925841d02dc09fbdc118597196a0b32),
    (0x000102030405060708090a0b0c0d0e0f, 0x00112233445566778899aabbccddeeff, 0x69c4e0d86a7b0430d8cdb78070b4c55a),
]

# GCM spec test cases (key, nonce, counter, plaintext, ciphertext)
# reference https://csrc.nist.rip/groups/ST/toolkit/BCM/documents/proposedmodes/gcm/gcm-spec.pdf#page=29
GCM_VECTORS = [
    (0, 0, 2, 0, 0x0388dace60b6a392f328c2b971b2fe78),
    (0xfeffe9928665731c6d6a8f9467308308, 0xcafebabefacedbaddecaf888, 2,
     0xd9313225f88406e5a55909c5aff5269a, 0x42831ec2217774244b7221b784d0d49c),
]


def drive(dut, block):
    """block is (key, nonce, counter, data)."""
    key, nonce, counter, data = block
    dut.secret.value = key
    dut.nonce.value = nonce
    dut.counter.value = counter
    dut.data_in.value = data
    dut.data_in_valid.value = 1


@cocotb.test()
async def test_aes(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.en.value = 0
    dut.data_in_valid.value = 0
    dut.data_in.value = 0
    dut.nonce.value = 0
    dut.counter.value = 0
    dut.secret.value = 0
    await reset(dut.rst, dut.clk)

    # Sanity check the software.
    for key, plaintext, ciphertext in AES_VECTORS:
        assert aes128_encrypt(key, plaintext) == ciphertext
    for key, nonce, counter, plaintext, ciphertext in GCM_VECTORS:
        assert aes_ctr(key, nonce, counter, plaintext) == ciphertext

    # generate all test datapoints.
    blocks = [(key, plaintext >> 32, plaintext & 0xFFFFFFFF, 0) for key, plaintext, _ in AES_VECTORS]
    blocks += [(key, nonce, counter, plaintext) for key, nonce, counter, plaintext, _ in GCM_VECTORS]
    key = getrandbits(128)
    nonce = getrandbits(96)
    blocks += [(key, nonce, i, getrandbits(128)) for i in range(20)]

    # one block per cycle, each comes out AES_DELAY cycles later. perfect stream :0
    dut.en.value = 1
    for i in range(len(blocks) + AES_DELAY):
        if i < len(blocks):
            drive(dut, blocks[i])
        else:
            dut.data_in_valid.value = 0
        await ClockCycles(dut.clk, 1)
        if i >= AES_DELAY:
            assert dut.encrypted_out_valid.value == 1
            assert dut.encrypted_out.value == aes_ctr(*blocks[i - AES_DELAY])
        else:
            assert dut.encrypted_out_valid.value == 0
    await ClockCycles(dut.clk, 1)
    assert dut.encrypted_out_valid.value == 0

    # fill the pipeline, then stall it with junk on the inputs.
    stalled = [(key, nonce, 100 + i, getrandbits(128)) for i in range(AES_DELAY)]
    for b in stalled:
        drive(dut, b)
        await ClockCycles(dut.clk, 1)
    dut.en.value = 0
    drive(dut, (getrandbits(128), getrandbits(96), 0, getrandbits(128)))
    for _ in range(5):
        await ClockCycles(dut.clk, 1)
        assert dut.encrypted_out_valid.value == 1
        assert dut.encrypted_out.value == aes_ctr(*stalled[0])

    # nothing should have moved or been lost, and the junk shouldn't show up.
    dut.en.value = 1
    dut.data_in_valid.value = 0
    for b in stalled:
        await ClockCycles(dut.clk, 1)
        assert dut.encrypted_out_valid.value == 1
        assert dut.encrypted_out.value == aes_ctr(*b)
    await ClockCycles(dut.clk, 1)
    assert dut.encrypted_out_valid.value == 0


def test_aes_runner():
    """Simulate aes using the Python runner."""
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [
        proj_path / "hdl" / "crypto_common.sv",
    ]
    build_test_args = ["-Wall"]
    parameters = {}
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "aes"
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
    test_aes_runner()
