# SPDX-License-Identifier: BSD-2-Clause
# Print where faulthandler's sigaltstack lies relative to the thread stack, in binCFI's terms
# (signed difference of the low 32 bits of the addresses).
import ctypes, faulthandler
faulthandler.enable()
class stack_t(ctypes.Structure):
    _fields_ = [("ss_sp", ctypes.c_void_p), ("ss_flags", ctypes.c_int), ("ss_size", ctypes.c_size_t)]
old = stack_t(); ctypes.CDLL(None).sigaltstack(None, ctypes.byref(old))
end = int([l for l in open("/proc/self/maps") if "[stack]" in l][0].split()[0].split("-")[1], 16)
i32 = lambda v: ((v & 0xffffffff) ^ 0x80000000) - 0x80000000     # binCFI compares slots with sub+jg on 32 bits
d = i32(old.ss_sp + old.ss_size) - i32(end - 0x10000)
print("altstack", hex(old.ss_sp), "size", old.ss_size, "stack end", hex(end), "->", "ABOVE" if d > 0 else "below", flush=True)
import os, random, signal, sys, time
N = 10000
sigs = []
def first_handler(signum, frame):
    signal.setitimer(signal.ITIMER_REAL, 1e-6 + random.random() * 1e-5)
def second_handler(signum=None, frame=None):
    sigs.append(signum)
signal.signal(signal.SIGPROF, first_handler)
signal.signal(signal.SIGUSR1, first_handler)
signal.signal(signal.SIGALRM, second_handler)
expected = 0; deadline = time.monotonic() + 30
while expected < N:
    os.kill(os.getpid(), signal.SIGPROF); expected += 1
    while len(sigs) < expected and time.monotonic() < deadline: time.sleep(1e-5)
    os.kill(os.getpid(), signal.SIGUSR1); expected += 1
    while len(sigs) < expected and time.monotonic() < deadline: time.sleep(1e-5)
print("ok", len(sigs), "of", N)
