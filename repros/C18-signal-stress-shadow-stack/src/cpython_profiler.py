# SPDX-License-Identifier: BSD-2-Clause
# A sampling-profiler-like load: SIGPROF at 1 kHz of CPU time (setitimer ITIMER_PROF), faulthandler on,
# ordinary CPU work for up to 60 s. Prints the altstack ranking first (see cpython_stress.py).
import ctypes, faulthandler, signal, sys, time
faulthandler.enable()
class stack_t(ctypes.Structure):
    _fields_ = [("ss_sp", ctypes.c_void_p), ("ss_flags", ctypes.c_int), ("ss_size", ctypes.c_size_t)]
old = stack_t(); ctypes.CDLL(None).sigaltstack(None, ctypes.byref(old))
end = int([l for l in open("/proc/self/maps") if "[stack]" in l][0].split()[0].split("-")[1], 16)
i32 = lambda v: ((v & 0xffffffff) ^ 0x80000000) - 0x80000000
print("altstack", "ABOVE" if i32(old.ss_sp + old.ss_size) > i32(end - 0x10000) else "below", flush=True)
n = 0
def on_prof(signum, frame):
    global n; n += 1
signal.signal(signal.SIGPROF, on_prof)
signal.setitimer(signal.ITIMER_PROF, 0.001, 0.001)
t0 = time.time()
DUR = float(sys.argv[1]) if len(sys.argv) > 1 else 60
while time.time() - t0 < DUR:
    sum(i * i for i in range(1000))
    if n % 50 == 0: print("samples", n, "at %.1fs" % (time.time() - t0), flush=True)
print("ok", n, "samples in %g s" % DUR)
signal.setitimer(signal.ITIMER_PROF, 0)
