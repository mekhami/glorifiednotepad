defmodule Indie.DoodleAnimationTest do
  use Indie.DataCase

  alias Indie.Doodle
  alias Indie.Doodle.Animation

  describe "create_animation/1" do
    test "creates animation with valid attrs" do
      attrs = %{x1: 10, y1: 10, x2: 110, y2: 110}
      assert {:ok, %Animation{} = anim} = Doodle.create_animation(attrs)
      assert anim.x1 == 10
      assert anim.frame_count == 1
      assert anim.fps == 4
    end

    test "rejects region wider than 200 units" do
      attrs = %{x1: 0, y1: 0, x2: 201, y2: 100}
      assert {:error, changeset} = Doodle.create_animation(attrs)
      assert %{x2: [_]} = errors_on(changeset)
    end

    test "rejects region taller than 200 units" do
      attrs = %{x1: 0, y1: 0, x2: 100, y2: 201}
      assert {:error, changeset} = Doodle.create_animation(attrs)
      assert %{x2: [_]} = errors_on(changeset)
    end

    test "allows exactly 200x200 region" do
      attrs = %{x1: 0, y1: 0, x2: 200, y2: 200}
      assert {:ok, _} = Doodle.create_animation(attrs)
    end
  end

  describe "list_animations/0" do
    test "returns empty list when no animations" do
      assert Doodle.list_animations() == []
    end

    test "returns all saved animations" do
      {:ok, _} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 50, y2: 50})
      {:ok, _} = Doodle.create_animation(%{x1: 100, y1: 100, x2: 150, y2: 150})
      assert length(Doodle.list_animations()) == 2
    end
  end

  describe "get_animation!/1" do
    test "returns the animation" do
      {:ok, anim} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 50, y2: 50})
      assert Doodle.get_animation!(anim.id).id == anim.id
    end

    test "raises on missing id" do
      assert_raise Ecto.NoResultsError, fn -> Doodle.get_animation!(999_999) end
    end
  end

  describe "update_animation/2" do
    test "updates frame_count" do
      {:ok, anim} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 50, y2: 50})
      {:ok, updated} = Doodle.update_animation(anim, %{frame_count: 5})
      assert updated.frame_count == 5
    end

    test "rejects frame_count > 8" do
      {:ok, anim} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 50, y2: 50})
      {:error, changeset} = Doodle.update_animation(anim, %{frame_count: 9})
      assert %{frame_count: [_]} = errors_on(changeset)
    end
  end

  describe "save_animation_frames/2 and get_animation_pixels/1" do
    test "saves frames and retrieves pixels grouped by frame" do
      {:ok, anim} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 50, y2: 50})

      frames = [
        %{"frame" => 0, "pixels" => [%{"x" => 5, "y" => 5, "color" => "#FF0000"}]},
        %{"frame" => 1, "pixels" => [%{"x" => 5, "y" => 5, "color" => "#0000FF"}]}
      ]

      {:ok, _} = Doodle.save_animation_frames(anim, frames)

      by_frame = Doodle.get_animation_pixels(anim.id)

      assert [%{x: 5, y: 5, color: "#FF0000", frame: 0}] = Map.get(by_frame, 0)
      assert [%{x: 5, y: 5, color: "#0000FF", frame: 1}] = Map.get(by_frame, 1)
    end

    test "save_animation_frames replaces existing frame data" do
      {:ok, anim} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 50, y2: 50})

      {:ok, _} =
        Doodle.save_animation_frames(anim, [
          %{"frame" => 0, "pixels" => [%{"x" => 1, "y" => 1, "color" => "#FF0000"}]}
        ])

      {:ok, _} =
        Doodle.save_animation_frames(anim, [
          %{"frame" => 0, "pixels" => [%{"x" => 2, "y" => 2, "color" => "#00FF00"}]}
        ])

      by_frame = Doodle.get_animation_pixels(anim.id)
      frame0 = Map.get(by_frame, 0, [])

      # Old pixel gone, new pixel present
      refute Enum.any?(frame0, &(&1.x == 1 and &1.y == 1))
      assert Enum.any?(frame0, &(&1.x == 2 and &1.y == 2))
    end
  end

  describe "save_pixels/1 with animated regions" do
    test "pixel outside animation region saves as static" do
      {:ok, anim} = Doodle.create_animation(%{x1: 100, y1: 100, x2: 200, y2: 200})

      Doodle.save_animation_frames(anim, [
        %{"frame" => 0, "pixels" => []},
        %{"frame" => 1, "pixels" => []}
      ])

      {:ok, updated_anim} = Doodle.update_animation(anim, %{frame_count: 2})
      _updated_anim = updated_anim

      result = Doodle.save_pixels([%{"x" => 10, "y" => 10, "color" => "#FF0000"}])
      assert length(result.saved) == 1

      # Verify it's in doodle_pixels as a static pixel
      pixels = Indie.Repo.all(Indie.Doodle.Pixel)
      static = Enum.filter(pixels, &is_nil(&1.animation_id))
      assert Enum.any?(static, &(&1.x == 10 and &1.y == 10))
    end

    test "batch containing the same coordinate twice saves without crashing" do
      pixels = [
        %{"x" => 5, "y" => 5, "color" => "#FF0000"},
        %{"x" => 6, "y" => 5, "color" => "#FF0000"},
        %{"x" => 6, "y" => 5, "color" => "#00FF00"}
      ]

      result = Doodle.save_pixels(pixels)

      static = Indie.Repo.all(from(p in Indie.Doodle.Pixel, where: is_nil(p.animation_id)))
      assert Enum.count(static, &(&1.x == 6 and &1.y == 5)) == 1
      assert Enum.find(static, &(&1.x == 6 and &1.y == 5)).color == "#00FF00"
      assert length(result.saved) == 2
    end

    test "batch that draws then erases the same coordinate leaves it empty" do
      Doodle.save_pixels([%{"x" => 7, "y" => 7, "color" => "#FF0000"}])

      Doodle.save_pixels([
        %{"x" => 7, "y" => 7, "color" => "#FF0000"},
        %{"x" => 7, "y" => 7, "color" => "#df9390"}
      ])

      static = Indie.Repo.all(from(p in Indie.Doodle.Pixel, where: is_nil(p.animation_id)))
      refute Enum.any?(static, &(&1.x == 7 and &1.y == 7))
    end

    test "static pixel inside animation region saves as static and removes from all frames" do
      {:ok, anim} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 100, y2: 100})

      {:ok, _} =
        Doodle.save_animation_frames(anim, [
          %{"frame" => 0, "pixels" => [%{"x" => 50, "y" => 50, "color" => "#0000FF"}]},
          %{"frame" => 1, "pixels" => [%{"x" => 50, "y" => 50, "color" => "#0000FF"}]}
        ])

      result = Doodle.save_pixels([%{"x" => 50, "y" => 50, "color" => "#FF0000"}])

      # Returns as a saved static pixel
      assert Enum.any?(result.saved, &(&1.x == 50 and &1.y == 50))
      assert anim.id in result.modified_animation_ids

      # Stored as static pixel
      static =
        Indie.Repo.all(from(p in Indie.Doodle.Pixel, where: is_nil(p.animation_id)))

      assert Enum.any?(static, &(&1.x == 50 and &1.y == 50 and &1.color == "#FF0000"))

      # Removed from all animation frames
      by_frame = Doodle.get_animation_pixels(anim.id)
      refute Enum.any?(Map.get(by_frame, 0, []), &(&1.x == 50 and &1.y == 50))
      refute Enum.any?(Map.get(by_frame, 1, []), &(&1.x == 50 and &1.y == 50))
    end

    test "eraser pixel inside animation region removes from all frames" do
      {:ok, anim} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 100, y2: 100})

      Doodle.save_animation_frames(anim, [
        %{"frame" => 0, "pixels" => [%{"x" => 50, "y" => 50, "color" => "#FF0000"}]},
        %{"frame" => 1, "pixels" => [%{"x" => 50, "y" => 50, "color" => "#0000FF"}]}
      ])

      {:ok, _} = Doodle.update_animation(anim, %{frame_count: 2})

      Doodle.save_pixels([%{"x" => 50, "y" => 50, "color" => "#df9390"}])

      by_frame = Doodle.get_animation_pixels(anim.id)

      refute Enum.any?(Map.get(by_frame, 0, []), &(&1.x == 50 and &1.y == 50))
      refute Enum.any?(Map.get(by_frame, 1, []), &(&1.x == 50 and &1.y == 50))
    end
  end

  describe "save_animation_frames/2 overlap cleanup" do
    test "same (x, y, frame) in B deletes that pixel from A" do
      {:ok, anim_a} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 50, y2: 50})
      {:ok, anim_b} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 50, y2: 50})

      # A has TWO pixels — (5,5) will be claimed by B, (8,8) will remain
      {:ok, _} = Doodle.update_animation(anim_a, %{frame_count: 1})

      {:ok, _} =
        Doodle.save_animation_frames(anim_a, [
          %{
            "frame" => 0,
            "pixels" => [
              %{"x" => 5, "y" => 5, "color" => "#FF0000"},
              %{"x" => 8, "y" => 8, "color" => "#FF0000"}
            ]
          }
        ])

      # B saves pixel at (5,5) frame 0 — should delete A's pixel there only
      {:ok, _} = Doodle.update_animation(anim_b, %{frame_count: 1})

      {:ok, result} =
        Doodle.save_animation_frames(anim_b, [
          %{"frame" => 0, "pixels" => [%{"x" => 5, "y" => 5, "color" => "#0000FF"}]}
        ])

      # A's pixel at (5,5) gone
      a_pixels = Doodle.get_animation_pixels(anim_a.id)
      refute Enum.any?(Map.get(a_pixels, 0, []), &(&1.x == 5 and &1.y == 5))

      # B's pixel present
      b_pixels = Doodle.get_animation_pixels(anim_b.id)

      assert Enum.any?(
               Map.get(b_pixels, 0, []),
               &(&1.x == 5 and &1.y == 5 and &1.color == "#0000FF")
             )

      # A still has pixel at (8,8) so A's record survives
      assert Doodle.get_animation!(anim_a.id)
      refute anim_a.id in result.deleted_animation_ids
    end

    test "fully overwritten A is deleted" do
      {:ok, anim_a} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 50, y2: 50})
      {:ok, anim_b} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 50, y2: 50})

      {:ok, _} =
        Doodle.save_animation_frames(anim_a, [
          %{"frame" => 0, "pixels" => [%{"x" => 5, "y" => 5, "color" => "#FF0000"}]}
        ])

      {:ok, result} =
        Doodle.save_animation_frames(anim_b, [
          %{"frame" => 0, "pixels" => [%{"x" => 5, "y" => 5, "color" => "#0000FF"}]}
        ])

      # A's record deleted (no pixels remain)
      assert_raise Ecto.NoResultsError, fn -> Doodle.get_animation!(anim_a.id) end
      assert anim_a.id in result.deleted_animation_ids
    end

    test "different frame — A's pixel survives" do
      {:ok, anim_a} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 50, y2: 50})
      {:ok, anim_b} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 50, y2: 50})

      # A has pixel at (5,5) frame 0
      {:ok, _} =
        Doodle.save_animation_frames(anim_a, [
          %{"frame" => 0, "pixels" => [%{"x" => 5, "y" => 5, "color" => "#FF0000"}]}
        ])

      # B only specifies frame 1 at (5,5) — different frame
      {:ok, result} =
        Doodle.save_animation_frames(anim_b, [
          %{"frame" => 1, "pixels" => [%{"x" => 5, "y" => 5, "color" => "#0000FF"}]}
        ])

      # A's frame 0 pixel untouched
      a_pixels = Doodle.get_animation_pixels(anim_a.id)
      assert Enum.any?(Map.get(a_pixels, 0, []), &(&1.x == 5 and &1.y == 5))

      # A not deleted
      assert Doodle.get_animation!(anim_a.id)
      refute anim_a.id in result.deleted_animation_ids
    end

    test "partial overlap — A keeps non-overlapping pixels" do
      {:ok, anim_a} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 50, y2: 50})
      {:ok, anim_b} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 50, y2: 50})

      # A has two pixels in frame 0
      {:ok, _} =
        Doodle.save_animation_frames(anim_a, [
          %{
            "frame" => 0,
            "pixels" => [
              %{"x" => 5, "y" => 5, "color" => "#FF0000"},
              %{"x" => 10, "y" => 10, "color" => "#FF0000"}
            ]
          }
        ])

      # B only claims (5,5) frame 0
      {:ok, result} =
        Doodle.save_animation_frames(anim_b, [
          %{"frame" => 0, "pixels" => [%{"x" => 5, "y" => 5, "color" => "#0000FF"}]}
        ])

      # A keeps (10,10) frame 0
      a_pixels = Doodle.get_animation_pixels(anim_a.id)
      assert Enum.any?(Map.get(a_pixels, 0, []), &(&1.x == 10 and &1.y == 10))
      refute Enum.any?(Map.get(a_pixels, 0, []), &(&1.x == 5 and &1.y == 5))

      # A record survives
      assert Doodle.get_animation!(anim_a.id)
      refute anim_a.id in result.deleted_animation_ids
    end

    test "out-of-bounds pixels are silently rejected" do
      {:ok, anim} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 10, y2: 10})

      {:ok, _result} =
        Doodle.save_animation_frames(anim, [
          %{
            "frame" => 0,
            "pixels" => [
              # valid
              %{"x" => 5, "y" => 5, "color" => "#FF0000"},
              # out of bounds
              %{"x" => 50, "y" => 50, "color" => "#00FF00"}
            ]
          }
        ])

      by_frame = Doodle.get_animation_pixels(anim.id)
      frame0 = Map.get(by_frame, 0, [])

      assert Enum.any?(frame0, &(&1.x == 5 and &1.y == 5))
      refute Enum.any?(frame0, &(&1.x == 50 and &1.y == 50))
    end
  end

  describe "delete_animation/1" do
    test "deletes animation and cascades to pixels" do
      {:ok, anim} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 50, y2: 50})

      Doodle.save_animation_frames(anim, [
        %{"frame" => 0, "pixels" => [%{"x" => 5, "y" => 5, "color" => "#FF0000"}]}
      ])

      Doodle.delete_animation(anim.id)

      assert Doodle.list_animations() == []
      assert Doodle.get_animation_pixels(anim.id) == %{}
    end
  end

  describe "get_all_animation_pixels/0" do
    test "returns pixels grouped by animation_id then frame" do
      {:ok, anim_a} = Doodle.create_animation(%{x1: 0, y1: 0, x2: 50, y2: 50})
      {:ok, anim_b} = Doodle.create_animation(%{x1: 100, y1: 100, x2: 150, y2: 150})

      {:ok, _} =
        Doodle.save_animation_frames(anim_a, [
          %{"frame" => 0, "pixels" => [%{"x" => 5, "y" => 5, "color" => "#FF0000"}]},
          %{"frame" => 1, "pixels" => [%{"x" => 6, "y" => 6, "color" => "#00FF00"}]}
        ])

      {:ok, _} =
        Doodle.save_animation_frames(anim_b, [
          %{"frame" => 0, "pixels" => [%{"x" => 105, "y" => 105, "color" => "#0000FF"}]}
        ])

      all = Doodle.get_all_animation_pixels()

      assert map_size(all) == 2
      assert [%{x: 5, y: 5, color: "#FF0000"}] = get_in(all, [anim_a.id, 0])
      assert [%{x: 6, y: 6, color: "#00FF00"}] = get_in(all, [anim_a.id, 1])
      assert [%{x: 105, y: 105, color: "#0000FF"}] = get_in(all, [anim_b.id, 0])
    end

    test "returns empty map when no animations" do
      assert Doodle.get_all_animation_pixels() == %{}
    end
  end
end
