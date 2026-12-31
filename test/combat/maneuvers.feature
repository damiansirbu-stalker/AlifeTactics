Feature: Maneuvers

  Scenario: A maneuver goes on when its enemy goes down
    Given a stalker in a maneuver against one enemy, with other enemies still standing
    When that enemy dies or falls wounded
    Then the stalker keeps the maneuver going, facing the next man the move is about, and never stops and starts the same maneuver again
    And the maneuver ends only on arrival, its end check, the cap, or when nobody is left standing
    Fail: his enemy goes down while another still stands, and the stalker drops the maneuver, or drops it and starts the same one again at once
