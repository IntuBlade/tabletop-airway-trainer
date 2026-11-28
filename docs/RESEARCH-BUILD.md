# Research build

Notes for the blade-enabled research build. It needs licensed device frameworks and a private airway model that are not in this repository.

## Live blade motion on a research iPhone

With access to the licensed device frameworks, set `TRAINER_BLADE_SDK` to their local directory and run `ruby generate.rb`. Build the generated **TabletopTrainerBlade** project for the phone. The SDK requires versioned app metadata. The generated project contains local paths and is excluded from source control.

Print the [US Letter trainer QR sheet](../Artwork/trainer-qr-print-letter.pdf) at **Actual Size (100%)**. Check that the distance between the two ruler ticks is 40 mm. If your print was resized, open **QR size** in blade practice and enter the measured width of the black square in millimeters, excluding the white border. Saving a different width starts a new reference at the teeth. The optional placed-head station uses the standard 40 mm sheet. Lay the sheet flat on the table. Choose **Practice with blade**. Hold the whole code in the blade view. Tracking automatically starts the rep at a preset angle just inside the teeth. In the research scene, forward and backward blade travel follows the bend from mouth to throat. Blade turns and sideways movement steer the view. Leave the print flat and still. After the first lock, the blade camera tracks overlapping detail on the tabletop, including when the QR leaves the frame. If the blade sees too little detail, the airway holds its last view. Aim back toward the same surface or the print to resume. A video interruption pauses the rep in place. After reconnecting, show the same stationary QR to resume. Leaving blade practice or changing the print width clears the session. Tap **Reset to teeth** to start again from the current blade position.

The optional local build input `TRAINER_RESEARCH_SCENE` accepts an authorized, meter-scale USDZ named `PrivateAirway.usdz` in camera-local coordinates. It is used in the live-motion screen. The default renderer uses schematic geometry.

For a private single-mesh airway with vertex colors, [the Blender authoring script](../Tools/author_airway.py) creates an editable Blender scene and a textured USDZ for the research build. Run it on macOS with Blender 4.2's Python module, NumPy, and the Apple USD tools:

```sh
python Tools/author_airway.py /path/to/original/PrivateAirway.usdz /path/to/private/output
```

For regional tissue colors and surface finishes, add `--region-manifest /path/to/mesh.json`. The matching binary mesh and landmark labels must sit beside that manifest as `mesh.bin` and `mesh.landmarks.json`.

For the studio pass, install the Blender authoring add-ons [Ucupaint](https://github.com/ucupumar/ucupaint/tree/64f829b), [ActionPoser](https://github.com/Arminando/ActionPoser/tree/b26a7e8) and [Tissue](https://github.com/alessandro-zomparelli/tissue/tree/d7f4c32) on the authoring machine. Add `--studio` to the regional authoring command. The studio mesh needs tongue, epiglottis and cord labels and a lift field. In the saved Blender scene, move the **Lift** pose bone along local X from 0 to 10 mm to preview rest, partial lift and full exposure. The exporter bakes the materials and samples the pose for the phone.

If that mesh provides a lift field and vallecula landmark, the live renderer also responds to tracked blade elevation near the pocket. Lowering or withdrawing the blade releases the tissue. This is a pose-driven training approximation.

A measured blade profile can register the camera path and contact tip together on a particular studio export. Run the registration step before generating the local research project.

```sh
python Tools/register_blade.py private/studio/PrivateAirway.usdz private/blade-guide.json private/registered/PrivateAirway.usdz
```

The profile names the source package by `airway_sha256`. Supply `tip_in_lens_m` in lens coordinates, with forward along −Z. In airway space supply `entry_lens_m`, `middle_tip_m`, `seated_tip_m` on the resting pocket and `raised_tip_m` along its lift axis. Supply unit lens quaternions `entry_wxyz` and `seated_wxyz` in scalar-first order. The trainer derives lens travel from the resulting curve. It carries one rigid lens-to-tip offset through advance, rotation, lift and withdrawal. Older research assets continue to use their existing path.

Pass the exported `/path/to/private/output/PrivateAirway.usdz` as `TRAINER_RESEARCH_SCENE` when generating the blade-enabled project. Store the source mesh, generated textures, Blender scene and rendered previews in the private workspace.
