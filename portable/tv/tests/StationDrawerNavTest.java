package org.micro23.micropandora.tv32;

import static org.micro23.micropandora.tv32.StationDrawerNav.*;

public final class StationDrawerNavTest {
  static void check(boolean ok) {if(!ok) throw new AssertionError("Stations drawer focus regression");}
  public static void main(String[] args) {
    for(boolean playing:new boolean[]{true,false}) {
      check(horizontal(SEARCH,true,playing)==ADD);
      check(horizontal(ADD,false,playing)==SEARCH);
    }
    check(horizontal(SEARCH,true,true,false)==CLOSE);
    check(horizontal(SEARCH,true,false,false)==PLAYER);
    check(horizontal(0,true,true)==CLOSE);
    check(horizontal(99,true,true)==CLOSE);
    check(horizontal(0,true,false)==PLAYER);
    check(horizontal(0,false,true)==UNHANDLED); // row left keeps the existing pin action
    System.out.println("Stations drawer Right reaches Add during playback; Right from a station closes.");
  }
}
