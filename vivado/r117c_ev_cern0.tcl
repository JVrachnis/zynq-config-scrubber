# Rev. 1.17c first light: CERN_0 shape (two adjacent frames with a word-50 check bit, two frames 18/19 minors
# later with one word-92 bit) in TOP column 55, frames 0x001B90/91 + 0x001BA2/A3. All four frames hold no
# essential bit in r117c_test (an injector mis-plant there cannot upset the design; C6_01 in column 44 was
# spoiled by one: 69 garbage words written into a live-logic frame, 0x40161A).
set EVENTS {
  {cern0e_p1 {0x001B90 50 0x00000004} {0x001B91 50 0x00000002} {0x001BA2 92 0x80000000} {0x001BA3 92 0x80000000}}
}
