-------------------------------------------------------------------------------
-- Measured xc7z010 column geometry (2026-08-29, SYNDROMEVALID-qualified ILA
-- capture of the init sweep; see devicefiles/Zynq7010_column_map.txt).
-- Minor counts per column, per half. Columns outside the scrubber's range
-- (top cols 0..17) read 0 and are treated as invalid.
--
-- Rev. 1.17b (2026-11-24): the table holds REAL FRAMES. Top column 55 and
-- bottom columns 0 and 55 read 43 until now: that count came from the FAR
-- values of a continuous sweep and included one of the two ROW PAD FRAMES the
-- device streams after column 55 of each half. The columns have 42 frames
-- (last 0x001BA9 / 0x401BA9). Measured on silicon (campaign/2026-11-24_rev117
-- README A.1): at the row end the FAR output HOLDS the last frame's address
-- for one more pulse and then shows 0x400000 (top) or 0x800000 (bottom); the
-- pad frames read all-zero and raise no flag. A bounded pass over 43 frames
-- read the first pad frame, whose pulse at the bottom end (FAR 0x800000) was
-- attributed to "minor 0, no error" and made the handler drop the group.
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package device_geometry_pkg is
  type col_minors_arr_t is array (0 to 55) of natural;
  -- Frame a SYNDROMEVALID pulse belongs to, from the 1-cycle-delayed FAR:
  -- normally far_d - 1; when far_d sits at a column base (minor = 0) the
  -- just-finished frame is the LAST minor of the PREVIOUS column
  -- (ILA-measured identity, exact with the measured geometry).
  function attributed_frame(far_d : std_logic_vector(25 downto 0);
                            top   : col_minors_arr_t;
                            bot   : col_minors_arr_t)
    return std_logic_vector;
  -- Rev. 1.17b: frames STREAMED by one continuous readback from frame
  -- `first` to the LAST FRAME OF THE COLUMN `last` points into: the real
  -- frames of every column on the way plus the two pad frames after column 55
  -- of the top half when the sweep runs on into the bottom half. Whole
  -- columns, because that is what the bounded scan passes read (pass_frames):
  -- golden sweep and passes must cover the same frames. (On the device `last`
  -- = 0x401BA9 IS the last frame of its column.) This is the length of the
  -- golden (init) sweep - it ends on this COUNT, not on a FAR value (0 =
  -- cannot be resolved: a column without measured geometry on the way).
  function sweep_frames(first : std_logic_vector(25 downto 0);
                        last  : std_logic_vector(25 downto 0);
                        top   : col_minors_arr_t;
                        bot   : col_minors_arr_t)
    return natural;
  -- Rev. 1.17b: far is the last frame of a half-row (last minor of column 55)
  function row_last_frame(far : std_logic_vector(25 downto 0);
                          top : col_minors_arr_t;
                          bot : col_minors_arr_t)
    return boolean;
  constant top_col_minors_c : col_minors_arr_t := (
    0 => 0,
    1 => 0,
    2 => 0,
    3 => 0,
    4 => 0,
    5 => 0,
    6 => 0,
    7 => 0,
    8 => 0,
    9 => 0,
    10 => 0,
    11 => 0,
    12 => 0,
    13 => 0,
    14 => 0,
    15 => 0,
    16 => 0,
    17 => 0,
    18 => 36,  -- capture began at the col-18 first pulse; true count is 36
    19 => 36,
    20 => 36,
    21 => 36,
    22 => 28,
    23 => 36,
    24 => 36,
    25 => 28,
    26 => 36,
    27 => 36,
    28 => 36,
    29 => 36,
    30 => 36,
    31 => 36,
    32 => 36,
    33 => 36,
    34 => 30,
    35 => 36,
    36 => 36,
    37 => 36,
    38 => 36,
    39 => 30,
    40 => 36,
    41 => 36,
    42 => 28,
    43 => 36,
    44 => 36,
    45 => 36,
    46 => 28,
    47 => 36,
    48 => 36,
    49 => 28,
    50 => 36,
    51 => 36,
    52 => 36,
    53 => 36,
    54 => 30,
    55 => 42   -- Rev. 1.17b: was 43 (42 frames + the first row pad frame)
  );
  constant bot_col_minors_c : col_minors_arr_t := (
    0 => 42,   -- Rev. 1.17b: was 43 (the second pad frame of the top row end carries FAR 0x400000)
    1 => 30,
    2 => 36,
    3 => 36,
    4 => 36,
    5 => 36,
    6 => 28,
    7 => 36,
    8 => 36,
    9 => 28,
    10 => 36,
    11 => 36,
    12 => 36,
    13 => 36,
    14 => 28,
    15 => 36,
    16 => 36,
    17 => 28,
    18 => 36,
    19 => 36,
    20 => 36,
    21 => 36,
    22 => 28,
    23 => 36,
    24 => 36,
    25 => 28,
    26 => 36,
    27 => 36,
    28 => 36,
    29 => 36,
    30 => 36,
    31 => 36,
    32 => 36,
    33 => 36,
    34 => 30,
    35 => 36,
    36 => 36,
    37 => 36,
    38 => 36,
    39 => 30,
    40 => 36,
    41 => 36,
    42 => 28,
    43 => 36,
    44 => 36,
    45 => 36,
    46 => 28,
    47 => 36,
    48 => 36,
    49 => 28,
    50 => 36,
    51 => 36,
    52 => 36,
    53 => 36,
    54 => 30,
    55 => 42   -- Rev. 1.17b: was 43 (42 frames + the first row pad frame)
  );
end package device_geometry_pkg;

package body device_geometry_pkg is
  function attributed_frame(far_d : std_logic_vector(25 downto 0);
                            top   : col_minors_arr_t;
                            bot   : col_minors_arr_t)
    return std_logic_vector is
    variable col  : integer;
    variable half : std_logic;
    variable m    : integer;
    variable r    : std_logic_vector(25 downto 0);
  begin
    if far_d(6 downto 0) /= "0000000" then
      return std_logic_vector(unsigned(far_d) - 1);
    end if;
    col  := to_integer(unsigned(far_d(16 downto 7)));
    half := far_d(22);
    if col > 0 then
      col := col - 1;
    elsif half = '1' then
      half := '0'; col := 55;
    -- Rev. 1.17c (ILA X2_02, 2026-11-24): the pulse of the LAST frame of the
    -- bottom half (0x401BA9, the end of block 0) arrives with FAR already at
    -- 0x800000, the first address of block type 1 - at a row end the FAR
    -- output steps one cycle BEFORE the pulse. Without this branch the block
    -- bits were ignored and that pulse was attributed to 0x000000: "minor 0,
    -- no error" = the first frame of a new group to the handler, which
    -- dropped the group it had collected - no upset in bottom column 55 was
    -- ever flushed (silicon r117dA / r117b: 0/9, ecdone 0, skip declared).
    -- The same step at the top row end (FAR 0x400000) is the branch above.
    elsif far_d(25 downto 23) = "001" and far_d(21 downto 17) = "00000" then
      half := '1'; col := 55;
    end if;
    if half = '0' then m := top(col); else m := bot(col); end if;
    if m = 0 then m := 1; end if;
    r := (others => '0');
    r(22) := half;
    r(16 downto 7) := std_logic_vector(to_unsigned(col, 10));
    r(6 downto 0)  := std_logic_vector(to_unsigned(m - 1, 7));
    return r;
  end function;

  function sweep_frames(first : std_logic_vector(25 downto 0);
                        last  : std_logic_vector(25 downto 0);
                        top   : col_minors_arr_t;
                        bot   : col_minors_arr_t)
    return natural is
    variable cf, cl, pf, pl, m, n : integer;
  begin
    cf := to_integer(unsigned(first(16 downto 7)));
    cl := to_integer(unsigned(last(16 downto 7)));
    if cf > 55 or cl > 55 then return 0; end if;
    if first(25 downto 23) /= "000" or last(25 downto 23) /= "000" then return 0; end if;
    pf := cf; if first(22) = '1' then pf := pf + 56; end if;   -- position: half*56 + column
    pl := cl; if last(22)  = '1' then pl := pl + 56; end if;
    if pl < pf then return 0; end if;
    n := 0;
    for p in 0 to 111 loop
      if p < 56 then m := top(p); else m := bot(p - 56); end if;
      if p >= pf and p <= pl then
        if m = 0 then return 0; end if;
        n := n + m;
      end if;
      if p = pf then n := n - to_integer(unsigned(first(6 downto 0))); end if;           -- frames before `first`
    end loop;
    if pf < 56 and pl >= 56 then n := n + 2; end if;                                     -- row pad frames
    if n < 0 then return 0; end if;
    return n;
  end function;

  function row_last_frame(far : std_logic_vector(25 downto 0);
                          top : col_minors_arr_t;
                          bot : col_minors_arr_t)
    return boolean is
    variable m : integer;
  begin
    if far(25 downto 23) /= "000" or far(21 downto 17) /= "00000" then return false; end if;
    if to_integer(unsigned(far(16 downto 7))) /= 55 then return false; end if;
    if far(22) = '0' then m := top(55); else m := bot(55); end if;
    return m > 0 and to_integer(unsigned(far(6 downto 0))) = m - 1;
  end function;
end package body device_geometry_pkg;
