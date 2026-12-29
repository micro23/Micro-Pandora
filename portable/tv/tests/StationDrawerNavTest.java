package org.micro23.micropandora.tv32;

import static org.micro23.micropandora.tv32.StationDrawerNav.*;

public final class StationDrawerNavTest {
  static void check(boolean ok) {if(!ok) throw new AssertionError("Stations drawer focus regression");}
  public static void main(String[] args) {
    int[] changes = {0};
    Runnable toggle = () -> changes[0]++;
    check(!bookmark(false,true,0,toggle));
    check(!bookmark(true,false,0,toggle));
    check(changes[0] == 0);
    for (int repeat=0; repeat<40; repeat++) check(bookmark(true,true,repeat,toggle));
    check(changes[0] == 1);
    check(bookmark(true,true,0,toggle) && changes[0] == 2);
    System.out.println("Bookmark consumed a held press once and accepted the next press.");
    check(showLaunchGrid(false,false,""));             // first launch
    check(showLaunchGrid(false,true,""));              // initial station is loading
    check(!showLaunchGrid(false,true,"Next station")); // changing stations
    check(!showLaunchGrid(true,false,"Next station")); // ready
    check(showLaunchGrid(false,false,"Next station")); // failed or stopped
    for(boolean playing:new boolean[]{true,false}) {
      check(horizontal(SEARCH,true,playing)==ADD);
      check(horizontal(ADD,false,playing)==SEARCH);
    }
    check(horizontal(ADD,true,true)==CLOSE);
    check(horizontal(ADD,true,false)==PLAYER);
    check(horizontal(0,true,true)==CLOSE);
    check(horizontal(99,true,true)==CLOSE);
    check(horizontal(0,true,false)==PLAYER);
    check(horizontal(0,false,true)==UNHANDLED); // row left keeps the existing pin action
    System.out.println("Stations drawer Right reaches Add during playback; Right from a station closes.");
  }
}
