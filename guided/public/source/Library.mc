import Toybox.Lang;
module Library {
    const GROUPS = [
        {:name => "Mudgar", :kind => Equipment.TYPE_MUDGAR, :qty => 1, :first => 0, :ids => [Rez.JsonData.Guide0_0, Rez.JsonData.Guide0_1, Rez.JsonData.Guide0_2]},
        {:name => "Bulava", :kind => Equipment.TYPE_BULAVA, :qty => 1, :first => 0, :ids => [Rez.JsonData.Guide1_0, Rez.JsonData.Guide1_1, Rez.JsonData.Guide1_2]},
        {:name => "Two clubs", :kind => Equipment.TYPE_CLUBS, :qty => 2, :first => 0, :ids => [Rez.JsonData.Guide2_0, Rez.JsonData.Guide2_1, Rez.JsonData.Guide2_2]},
        {:name => "Single club", :kind => Equipment.TYPE_CLUBS, :qty => 1, :first => 0, :ids => [Rez.JsonData.Guide3_0, Rez.JsonData.Guide3_1, Rez.JsonData.Guide3_2]},
        {:name => "Mace", :kind => Equipment.TYPE_MACE, :qty => 1, :first => 0, :ids => [Rez.JsonData.Guide4_0, Rez.JsonData.Guide4_1, Rez.JsonData.Guide4_2]}
    ] as Array<Dictionary>;
    const SIDES = {"both" => Movement.SIDE_TWO_HANDED, "alternate" => Movement.SIDE_ALTERNATING, "left" => Movement.SIDE_LEFT, "right" => Movement.SIDE_RIGHT};
}
