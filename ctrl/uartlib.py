import serial

class Sampler:
    def __init__(self, SERIAL_PORT_NAME="CHANGE ME", BAUD_RATE=460800, DATA = [("test", 16, "d")]):
        self.ser = serial.Serial(SERIAL_PORT_NAME, BAUD_RATE)
        self.ser.reset_input_buffer()
        self.DATA = DATA
        self.DATA_BITS = sum(d[1] for d in DATA)
        self.DATA_BYTES = (self.DATA_BITS + 7) // 8
        self.PACKET_BYTES = self.DATA_BYTES + 1
        self.last_count = None

    def synchronize(self):
        sync = -1
        print("Attempting to synchronize...")
        while sync == -1:
            bytes = []
            for i in range(self.PACKET_BYTES * 100):
                bytes.append(int.from_bytes(self.ser.read(), 'little'))
    
            for r in range(self.PACKET_BYTES):
                is_sync = True
                first = bytes[r]
                for i in range(1, 100):
                    val = bytes[r + i * self.PACKET_BYTES]
                    if (val != ((first + i) % 256)):
                        is_sync = False
                if is_sync:
                    sync = r
                    self.last_count = bytes[r + 99 * self.PACKET_BYTES]
    
            if sync > 0:
                self.ser.read(sync)
    
            if sync == -1:
                print("Failed to synchronize, trying again...")
    
        print("Serial port synchronized")

    def get_sample(self):
        count = int.from_bytes(self.ser.read(), 'little')
        while (self.last_count != None) and (count != ((self.last_count + 1) % 256)):
            print("Detected synchronization issue")
            self.synchronize()
            count = int.from_bytes(self.ser.read(), 'little')

        self.last_count = count
        return int.from_bytes(self.ser.read(self.DATA_BYTES), 'little')

    def get_sample_dict(self):
        n = self.get_sample()
        pos = len(self.DATA) - 1
        output = {}
        while pos >= 0:
            output[self.DATA[pos][0]] = n & ((1 << self.DATA[pos][1]) - 1)
            n = (n >> self.DATA[pos][1])
            pos = pos - 1
        return output

    def print_sample_dict(self, samp):
        for d in self.DATA:
            print(f"{d[0]}: {format(samp[d[0]], d[2])}")
        print("\n")


    def get_raw_stream(self):
        return int.from_bytes(self.ser.read(), 'little')