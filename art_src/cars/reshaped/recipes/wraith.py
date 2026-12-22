"""Wraith: epic late braker. Black glass wedge: very long, very low, a short cabin set back."""
BASE = "wedge_01"


def shape(S):
    S.stretch_y(nose=0.16, middle=0.14, tail=0.12)
    S.roof(0.80)
    S.end_height("nose", 0.90)
    S.widen(0.94, z_lo=0.95)      # cabin narrows toward the roof
    S.widen(1.03, z_hi=0.75)      # wider stance
    S.end_width("nose", 0.95)
