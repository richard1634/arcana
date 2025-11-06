# Scatter Addon Setup Guide

The **Scatter** addon has been added to your project and is ready to use! This addon allows you to efficiently distribute grass (or other objects) using 3D curves and modifiers.

## Enabling the Plugin

1. Open **Project → Project Settings**
2. Go to the **Plugins** tab
3. Find **"Scatter"** in the list
4. Click the **Enable** checkbox
5. Restart Godot if prompted

## Basic Usage

### Step 1: Add a Scatter Node

1. In your scene, add a **Scatter** node (it appears in the node creation menu)
2. The Scatter node works like a Path3D - you can add points to create a curve

### Step 2: Add a ScatterItem

1. Add a **ScatterItem** as a child of the Scatter node
2. Add your grass prefab/mesh as a child of ScatterItem
3. This is the object that will be scattered

### Step 3: Configure Distribution

In the Scatter node inspector, you'll see:
- **Modifier Stack**: Add distribution modifiers (random, grid, poisson, etc.)
- **Use Instancing**: Enable for performance (creates MultiMesh)
- **Global Seed**: Random seed for reproducible results

### Step 4: Add Modifiers

Click the **Modifier Stack** section and add modifiers:
- **Distribute Inside Random**: Random distribution within the curve
- **Distribute Inside Grid**: Grid-based distribution
- **Distribute Inside Poisson**: Poisson disc sampling (more uniform)
- **Randomize Rotation**: Random rotation per instance
- **Randomize Scale**: Random scale per instance
- **Project On Floor**: Project instances onto terrain

### Step 5: Use with Your Grass System

You have two options:

#### Option A: Use Scatter Directly (Recommended for Complex Shapes)
- Use Scatter to define areas with curves
- Scatter will handle distribution
- Your grass shader will work on scattered instances

#### Option B: Use Integration Script (Recommended for Performance)
- Use the `scatter_grass_integration.gd` script
- It converts Scatter instances to MultiMesh for better performance
- Add the script to a node and set the `scatter_path_node` path

## Example Scene Setup

```
Main Scene
├── Scatter (Scatter node)
│   ├── ScatterItem
│   │   └── GrassPrefab (your grass mesh)
│   └── Modifiers (in inspector)
│       ├── Distribute Inside Random
│       ├── Randomize Rotation
│       └── Project On Floor
└── IntegrationNode (optional, with scatter_grass_integration.gd)
```

## Integration with Your Existing Grass

The `scatter_grass_integration.gd` script:
- Automatically finds Scatter instances
- Converts them to a MultiMesh for performance
- Uses your existing grass mesh and material
- Hides original Scatter instances

## Tips

1. **Use Instancing**: Always enable "Use Instancing" in Scatter for better performance
2. **Modifier Order Matters**: Modifiers are applied in order
3. **Rebuild**: Use the "Rebuild" button after changing the curve
4. **Chunking**: Scatter can be used for chunking - create multiple Scatter nodes for different areas

## Troubleshooting

### Scatter Node Not Appearing
- Make sure the plugin is enabled in Project Settings → Plugins
- Restart Godot
- Check that the folder is named exactly `addons/scatter`

### Instances Not Showing
- Check that ScatterItem has a mesh as a child
- Make sure "Use Instancing" is enabled
- Check the modifier stack - you need at least one distribution modifier

### Performance Issues
- Use the integration script to convert to MultiMesh
- Enable instancing
- Reduce preview count in editor
- Use distance culling (`grass_distance_culling.gd`)

## Compatibility Note

This Scatter addon was designed for Godot 3.x but should work with Godot 4.x. If you encounter issues:
- The addon uses `Spatial` which is now `Node3D` in Godot 4
- Some API calls may need updating
- The core functionality should still work

