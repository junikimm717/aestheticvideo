# AESthetic Video

Our 6.2050 Fall 2026 Final Project!

A system that allows two AMD Spartan-7 XC7S50 FPGA's to send live 720p encrypted
video data over some jumper wires.

Camera feed data is encrypted via a modified version of the AES-128-GCM
encryption scheme, and the 2 FPGA's communicate over 8 PMOD wires (and 2
grounds) using a multi-wire SPI protocol. Final throughput is on the ballpark of
17-20 frames/s, limited wholly by the SPI communication speed.

[Demo Video](https://www.youtube.com/watch?v=5tz3E8e_uPM)
