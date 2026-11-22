import serial

# set to proper serial port name
# find the port name using test_ports.py
SERIAL_PORT_NAME = "" # CHANGE ME
BAUD_RATE = 460800
DATA_BYTES = 16

PACKET_BYTES = DATA_BYTES + 1

ser = serial.Serial(SERIAL_PORT_NAME, BAUD_RATE)
ser.reset_input_buffer()
print("Serial port initialized")

def synchronize():
    sync = -1
    print("Attempting to synchronize...")
    while sync == -1:
        bytes = []
        for i in range(PACKET_BYTES * 100):
            bytes.append(int.from_bytes(ser.read(), 'little'))

        for r in range(PACKET_BYTES):
            is_sync = True
            first = bytes[r]
            for i in range(1, 100):
                val = bytes[r + i * PACKET_BYTES]
                if (val != ((first + i) % 256)):
                    is_sync = False
            if is_sync:
                sync = r

        if sync > 0:
            ser.read(sync)

        if sync == -1:
            print("Failed to synchronize, trying again...")

    print("Serial port synchronized")


synchronize()
data_stream = []
last_count = None
while True:
    count = int.from_bytes(ser.read(), 'little')
    if (last_count != None) and (count != ((last_count + 1) % 256)):
        print("Detected synchronization issue")
        synchronize()
        last_count = None
    else:
        data = int.from_bytes(ser.read(DATA_BYTES), 'little')
        print(f"Sample: {data}")
        data_stream.append(data)
        last_count = count


