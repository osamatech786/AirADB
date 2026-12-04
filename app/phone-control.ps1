Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Drawing

# Enable Windows 11 dark title bar
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class DwmApi {
    [DllImport("dwmapi.dll")]
    public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);
    public static void SetDarkTitleBar(IntPtr hwnd) {
        int useDark = 1;
        DwmSetWindowAttribute(hwnd, 20, ref useDark, 4);
        int captionColor = 0x001A130F; // #0F131A in 0x00BBGGRR
        DwmSetWindowAttribute(hwnd, 35, ref captionColor, 4);
    }
}
"@

# Persistent settings (stored in app/settings.json, git-ignored)
$scrcpyProcs    = @{}
$screenOffProcs = @{}
$pickedMap      = @{}
$settingsPath = Join-Path $PSScriptRoot "settings.json"
$cfg = @{
    qualityIndex          = 0
    screenOff             = $false
    alwaysOnTop           = $false
    stayAwake             = $false
    savedScreenOffTimeout = 0
    autoRefreshEnabled    = $true
    autoRefreshSeconds    = 5
    unlockMode            = ""
    unlockPin             = ""
    unlockPattern         = @()
}
if (Test-Path $settingsPath) {
    try {
        $loaded = Get-Content $settingsPath -Raw | ConvertFrom-Json
        foreach ($k in @($cfg.Keys)) {
            if ($null -ne $loaded.$k) { $cfg[$k] = $loaded.$k }
        }
    } catch {}
}
if (-not $cfg.unlockMode -and @($cfg.unlockPattern).Count -ge 2) {
    $cfg.unlockMode = "pattern"
}
function Save-Settings {
    $cfg | ConvertTo-Json | Set-Content $settingsPath -Encoding UTF8
}

# Build clean in-memory "A" window icon
function New-AppIconSource {
    $bmp = New-Object System.Drawing.Bitmap(32, 32)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = "AntiAlias"
    $bgBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(20, 26, 38))
    $g.FillRectangle($bgBrush, 0, 0, 32, 32)
    $fgBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(45, 212, 191))
    $font = New-Object System.Drawing.Font("Segoe UI", 18, [System.Drawing.FontStyle]::Bold)
    $sf = New-Object System.Drawing.StringFormat
    $sf.Alignment = "Center"; $sf.LineAlignment = "Center"
    $g.DrawString("A", $font, $fgBrush, (New-Object System.Drawing.RectangleF(0, 1, 32, 32)), $sf)
    $g.Dispose()
    $hIcon = $bmp.GetHicon()
    return [System.Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($hIcon, [System.Windows.Int32Rect]::Empty, [System.Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions())
}

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="AirADB" Width="960" Height="590"
        WindowStartupLocation="CenterScreen" ResizeMode="CanMinimize"
        Background="#0F131A" Foreground="#E6EDF3" FontFamily="Segoe UI">
    <Window.Resources>
        <Style x:Key="CardBorder" TargetType="Border">
            <Setter Property="Background" Value="#141A24"/>
            <Setter Property="BorderBrush" Value="#252F40"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="8"/>
        </Style>

        <Style x:Key="DarkCheckBox" TargetType="CheckBox">
            <Setter Property="Foreground" Value="#E6EDF3"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Background="Transparent">
                            <Border x:Name="Box" Width="18" Height="18" CornerRadius="4"
                                    Background="#18202C" BorderBrush="#4B5563" BorderThickness="1.4"
                                    VerticalAlignment="Center">
                                <Path x:Name="CheckMark" Data="M 3,8.5 L 6.5,12 L 13,4.5"
                                      Stroke="#0B131A" StrokeThickness="2.2" StrokeStartLineCap="Round"
                                      StrokeEndLineCap="Round" StrokeLineJoin="Round" Visibility="Collapsed"/>
                            </Border>
                            <ContentPresenter Margin="8,0,0,0" VerticalAlignment="Center"/>
                        </StackPanel>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="Box" Property="Background" Value="#2DD4BF"/>
                                <Setter TargetName="Box" Property="BorderBrush" Value="#2DD4BF"/>
                                <Setter TargetName="CheckMark" Property="Visibility" Value="Visible"/>
                            </Trigger>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Box" Property="BorderBrush" Value="#2DD4BF"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="GridPickCheckBox" TargetType="CheckBox">
            <Setter Property="HorizontalAlignment" Value="Center"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <Border x:Name="Box" Width="18" Height="18" CornerRadius="4"
                                Background="#18202C" BorderBrush="#4B5563" BorderThickness="1.4">
                            <Path x:Name="CheckMark" Data="M 3,8.5 L 6.5,12 L 13,4.5"
                                  Stroke="#0B131A" StrokeThickness="2.2" StrokeStartLineCap="Round"
                                  StrokeEndLineCap="Round" StrokeLineJoin="Round" Visibility="Collapsed"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="Box" Property="Background" Value="#2DD4BF"/>
                                <Setter TargetName="Box" Property="BorderBrush" Value="#2DD4BF"/>
                                <Setter TargetName="CheckMark" Property="Visibility" Value="Visible"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="DarkComboBox" TargetType="ComboBox">
            <Setter Property="Foreground" Value="#E6EDF3"/>
            <Setter Property="Background" Value="#1B2230"/>
            <Setter Property="BorderBrush" Value="#2E3A4E"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBox">
                        <Grid>
                            <ToggleButton x:Name="ToggleButton" Focusable="False"
                                          IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}"
                                          ClickMode="Press">
                                <ToggleButton.Template>
                                    <ControlTemplate TargetType="ToggleButton">
                                        <Border x:Name="Border" Background="#1B2230" BorderBrush="#2E3A4E"
                                                BorderThickness="1" CornerRadius="6" Padding="10,4">
                                            <Grid>
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="18"/>
                                                </Grid.ColumnDefinitions>
                                                <Path Grid.Column="1" Data="M 0,0 L 4,4 L 8,0" Stroke="#9CA3AF"
                                                      StrokeThickness="1.6" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                            </Grid>
                                        </Border>
                                        <ControlTemplate.Triggers>
                                            <Trigger Property="IsMouseOver" Value="True">
                                                <Setter TargetName="Border" Property="BorderBrush" Value="#3E4E68"/>
                                            </Trigger>
                                        </ControlTemplate.Triggers>
                                    </ControlTemplate>
                                </ToggleButton.Template>
                            </ToggleButton>
                            <ContentPresenter IsHitTestVisible="False" Margin="11,0,26,0"
                                              VerticalAlignment="Center" HorizontalAlignment="Left"
                                              Content="{TemplateBinding SelectionBoxItem}"/>
                            <Popup IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom"
                                   AllowsTransparency="True" Focusable="False" PopupAnimation="Fade">
                                <Border Background="#1B2230" BorderBrush="#2E3A4E" BorderThickness="1"
                                        CornerRadius="6" Margin="0,3,0,0" MinWidth="{TemplateBinding ActualWidth}">
                                    <ScrollViewer MaxHeight="160">
                                        <ItemsPresenter/>
                                    </ScrollViewer>
                                </Border>
                            </Popup>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
            <Setter Property="ItemContainerStyle">
                <Setter.Value>
                    <Style TargetType="ComboBoxItem">
                        <Setter Property="Foreground" Value="#E6EDF3"/>
                        <Setter Property="Background" Value="Transparent"/>
                        <Setter Property="Padding" Value="10,6"/>
                        <Setter Property="Template">
                            <Setter.Value>
                                <ControlTemplate TargetType="ComboBoxItem">
                                    <Border x:Name="Bd" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}">
                                        <ContentPresenter/>
                                    </Border>
                                    <ControlTemplate.Triggers>
                                        <Trigger Property="IsMouseOver" Value="True">
                                            <Setter TargetName="Bd" Property="Background" Value="#2A3548"/>
                                        </Trigger>
                                        <Trigger Property="IsSelected" Value="True">
                                            <Setter TargetName="Bd" Property="Background" Value="#253042"/>
                                        </Trigger>
                                    </ControlTemplate.Triggers>
                                </ControlTemplate>
                            </Setter.Value>
                        </Setter>
                    </Style>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="ActionButton" TargetType="Button">
            <Setter Property="Height" Value="36"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Foreground" Value="#E6EDF3"/>
            <Setter Property="Background" Value="#202838"/>
            <Setter Property="BorderBrush" Value="#2E3A4E"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Margin" Value="5,0"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="6" Padding="10,0">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.88"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.75"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>

    <Grid Margin="18,14,18,16">
        <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition x:Name="DrawerCol" Width="0"/>
        </Grid.ColumnDefinitions>

        <Grid Grid.Column="0">
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <!-- Header -->
            <Grid Grid.Row="0" Margin="0,0,0,12">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>

                <StackPanel Grid.Column="0" VerticalAlignment="Center">
                    <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                        <TextBlock Text="AirADB" FontSize="29" FontWeight="Bold" Foreground="#2DD4BF" Margin="0,-4,8,0"/>
                        <Button x:Name="BtnInfo" Content="i" Width="22" Height="22" Margin="0,2,0,0"
                                FontSize="12" FontWeight="Bold" Foreground="#9CA3AF" Background="#1B2230"
                                BorderBrush="#2E3A4E" BorderThickness="1" Cursor="Hand"
                                ToolTip="About AirADB &amp; Developer Info">
                            <Button.Template>
                                <ControlTemplate TargetType="Button">
                                    <Border x:Name="Bd" Background="{TemplateBinding Background}"
                                            BorderBrush="{TemplateBinding BorderBrush}"
                                            BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="11">
                                        <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                    </Border>
                                    <ControlTemplate.Triggers>
                                        <Trigger Property="IsMouseOver" Value="True">
                                            <Setter TargetName="Bd" Property="BorderBrush" Value="#2DD4BF"/>
                                            <Setter Property="Foreground" Value="#2DD4BF"/>
                                        </Trigger>
                                    </ControlTemplate.Triggers>
                                </ControlTemplate>
                            </Button.Template>
                        </Button>
                    </StackPanel>
                    <TextBlock Text="Wireless &amp; USB Android Workspace" FontSize="12.5" Foreground="#8B949E" Margin="1,1,0,0"/>
                </StackPanel>

                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                    <Border Style="{StaticResource CardBorder}" Width="120" Height="56" Margin="0,0,10,0">
                        <StackPanel VerticalAlignment="Center">
                            <TextBlock Text="TOTAL DEVICES" FontSize="9.5" FontWeight="SemiBold" Foreground="#8B949E" HorizontalAlignment="Center"/>
                            <TextBlock x:Name="KpiTotal" Text="0" FontSize="20" FontWeight="Bold" Foreground="#F0F6FC" HorizontalAlignment="Center"/>
                        </StackPanel>
                    </Border>
                    <Border Style="{StaticResource CardBorder}" Width="112" Height="56" Margin="0,0,10,0">
                        <StackPanel VerticalAlignment="Center">
                            <TextBlock Text="ONLINE" FontSize="9.5" FontWeight="SemiBold" Foreground="#8B949E" HorizontalAlignment="Center"/>
                            <TextBlock x:Name="KpiOnline" Text="0" FontSize="20" FontWeight="Bold" Foreground="#34D399" HorizontalAlignment="Center"/>
                        </StackPanel>
                    </Border>
                    <Border Style="{StaticResource CardBorder}" Width="120" Height="56">
                        <StackPanel VerticalAlignment="Center">
                            <TextBlock Text="LIVE DISPLAYS" FontSize="9.5" FontWeight="SemiBold" Foreground="#8B949E" HorizontalAlignment="Center"/>
                            <TextBlock x:Name="KpiMirrors" Text="0" FontSize="20" FontWeight="Bold" Foreground="#2DD4BF" HorizontalAlignment="Center"/>
                        </StackPanel>
                    </Border>
                </StackPanel>
            </Grid>

            <!-- Options Bar -->
            <Border Grid.Row="1" Style="{StaticResource CardBorder}" Padding="14,8" Margin="0,0,0,12">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <TextBlock Text="Quality" Foreground="#9CA3AF" FontSize="13" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <ComboBox x:Name="CmbQuality" Style="{StaticResource DarkComboBox}" Width="168" Height="30" Margin="0,0,22,0">
                        <ComboBoxItem Content="HD 1080p (4M)"/>
                        <ComboBoxItem Content="Balanced 720p (2M)"/>
                        <ComboBoxItem Content="Fast 480p (1M)"/>
                    </ComboBox>
                    <CheckBox x:Name="ChkScreenOff" Style="{StaticResource DarkCheckBox}" Content="Phone Screen Off" Margin="0,0,22,0"
                              ToolTip="Turn off physical phone display without locking (works with or without mirroring)"/>
                    <CheckBox x:Name="ChkOnTop" Style="{StaticResource DarkCheckBox}" Content="Always on Top" Margin="0,0,22,0"
                              ToolTip="Keep AirADB and mirrored scrcpy windows above other apps"/>
                    <CheckBox x:Name="ChkStayAwake" Style="{StaticResource DarkCheckBox}" Content="Stay Awake"
                              ToolTip="Prevent phone auto lock over WiFi and USB"/>
                </StackPanel>
            </Border>

            <!-- Device Grid -->
            <Border Grid.Row="2" Style="{StaticResource CardBorder}" Margin="0,0,0,12" ClipToBounds="True">
                <DataGrid x:Name="DeviceGrid" AutoGenerateColumns="False" CanUserAddRows="False"
                          CanUserDeleteRows="False" CanUserReorderColumns="False" CanUserResizeRows="False"
                          HeadersVisibility="Column" GridLinesVisibility="All"
                          HorizontalGridLinesBrush="#222B3B" VerticalGridLinesBrush="#222B3B"
                          RowHeight="34" SelectionMode="Single" SelectionUnit="FullRow"
                          BorderThickness="0" Foreground="#E6EDF3" FontSize="13">
                    <DataGrid.Background>
                        <DrawingBrush Viewport="0,0,1,34" ViewportUnits="Absolute" TileMode="Tile">
                            <DrawingBrush.Drawing>
                                <DrawingGroup>
                                    <GeometryDrawing Brush="#131924">
                                        <GeometryDrawing.Geometry>
                                            <RectangleGeometry Rect="0,0,1,34"/>
                                        </GeometryDrawing.Geometry>
                                    </GeometryDrawing>
                                    <GeometryDrawing>
                                        <GeometryDrawing.Pen>
                                            <Pen Brush="#1F2736" Thickness="1"/>
                                        </GeometryDrawing.Pen>
                                        <GeometryDrawing.Geometry>
                                            <LineGeometry StartPoint="0,34" EndPoint="1,34"/>
                                        </GeometryDrawing.Geometry>
                                    </GeometryDrawing>
                                </DrawingGroup>
                            </DrawingBrush.Drawing>
                        </DrawingBrush>
                    </DataGrid.Background>
                    <DataGrid.ColumnHeaderStyle>
                        <Style TargetType="DataGridColumnHeader">
                            <Setter Property="Background" Value="#161D2B"/>
                            <Setter Property="Foreground" Value="#9CA3AF"/>
                            <Setter Property="FontWeight" Value="SemiBold"/>
                            <Setter Property="FontSize" Value="12.5"/>
                            <Setter Property="Height" Value="34"/>
                            <Setter Property="Padding" Value="12,0"/>
                            <Setter Property="BorderBrush" Value="#252F40"/>
                            <Setter Property="BorderThickness" Value="0,0,1,1"/>
                        </Style>
                    </DataGrid.ColumnHeaderStyle>
                    <DataGrid.RowStyle>
                        <Style TargetType="DataGridRow">
                            <Setter Property="Background" Value="#141B27"/>
                            <Setter Property="BorderThickness" Value="0"/>
                            <Style.Triggers>
                                <Trigger Property="IsMouseOver" Value="True">
                                    <Setter Property="Background" Value="#1C2536"/>
                                </Trigger>
                                <Trigger Property="IsSelected" Value="True">
                                    <Setter Property="Background" Value="#1F293D"/>
                                </Trigger>
                            </Style.Triggers>
                        </Style>
                    </DataGrid.RowStyle>
                    <DataGrid.CellStyle>
                        <Style TargetType="DataGridCell">
                            <Setter Property="BorderThickness" Value="0"/>
                            <Setter Property="Background" Value="Transparent"/>
                            <Setter Property="Foreground" Value="#E6EDF3"/>
                            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
                            <Setter Property="Template">
                                <Setter.Value>
                                    <ControlTemplate TargetType="DataGridCell">
                                        <Border Background="{TemplateBinding Background}">
                                            <ContentPresenter VerticalAlignment="Center"/>
                                        </Border>
                                    </ControlTemplate>
                                </Setter.Value>
                            </Setter>
                        </Style>
                    </DataGrid.CellStyle>
                    <DataGrid.Columns>
                        <DataGridTemplateColumn Header="Pick" Width="62">
                            <DataGridTemplateColumn.HeaderStyle>
                                <Style TargetType="DataGridColumnHeader">
                                    <Setter Property="Background" Value="#161D2B"/>
                                    <Setter Property="Foreground" Value="#9CA3AF"/>
                                    <Setter Property="FontWeight" Value="SemiBold"/>
                                    <Setter Property="FontSize" Value="12.5"/>
                                    <Setter Property="Height" Value="34"/>
                                    <Setter Property="HorizontalContentAlignment" Value="Center"/>
                                    <Setter Property="BorderBrush" Value="#252F40"/>
                                    <Setter Property="BorderThickness" Value="0,0,1,1"/>
                                </Style>
                            </DataGridTemplateColumn.HeaderStyle>
                            <DataGridTemplateColumn.CellTemplate>
                                <DataTemplate>
                                    <CheckBox Style="{StaticResource GridPickCheckBox}" IsChecked="{Binding Picked, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}"/>
                                </DataTemplate>
                            </DataGridTemplateColumn.CellTemplate>
                        </DataGridTemplateColumn>
                        <DataGridTextColumn Header="Serial" Binding="{Binding Serial}" Width="165" IsReadOnly="True">
                            <DataGridTextColumn.ElementStyle>
                                <Style TargetType="TextBlock">
                                    <Setter Property="Padding" Value="12,0"/>
                                    <Setter Property="VerticalAlignment" Value="Center"/>
                                </Style>
                            </DataGridTextColumn.ElementStyle>
                        </DataGridTextColumn>
                        <DataGridTextColumn Header="Device Model" Binding="{Binding Model}" Width="*" IsReadOnly="True">
                            <DataGridTextColumn.ElementStyle>
                                <Style TargetType="TextBlock">
                                    <Setter Property="Padding" Value="12,0"/>
                                    <Setter Property="VerticalAlignment" Value="Center"/>
                                </Style>
                            </DataGridTextColumn.ElementStyle>
                        </DataGridTextColumn>
                        <DataGridTextColumn Header="Android" Binding="{Binding Android}" Width="90" IsReadOnly="True">
                            <DataGridTextColumn.HeaderStyle>
                                <Style TargetType="DataGridColumnHeader">
                                    <Setter Property="Background" Value="#161D2B"/>
                                    <Setter Property="Foreground" Value="#9CA3AF"/>
                                    <Setter Property="FontWeight" Value="SemiBold"/>
                                    <Setter Property="FontSize" Value="12.5"/>
                                    <Setter Property="Height" Value="34"/>
                                    <Setter Property="HorizontalContentAlignment" Value="Center"/>
                                    <Setter Property="BorderBrush" Value="#252F40"/>
                                    <Setter Property="BorderThickness" Value="0,0,1,1"/>
                                </Style>
                            </DataGridTextColumn.HeaderStyle>
                            <DataGridTextColumn.ElementStyle>
                                <Style TargetType="TextBlock">
                                    <Setter Property="TextAlignment" Value="Center"/>
                                    <Setter Property="VerticalAlignment" Value="Center"/>
                                </Style>
                            </DataGridTextColumn.ElementStyle>
                        </DataGridTextColumn>
                        <DataGridTextColumn Header="Battery" Binding="{Binding Battery}" Width="90" IsReadOnly="True">
                            <DataGridTextColumn.HeaderStyle>
                                <Style TargetType="DataGridColumnHeader">
                                    <Setter Property="Background" Value="#161D2B"/>
                                    <Setter Property="Foreground" Value="#9CA3AF"/>
                                    <Setter Property="FontWeight" Value="SemiBold"/>
                                    <Setter Property="FontSize" Value="12.5"/>
                                    <Setter Property="Height" Value="34"/>
                                    <Setter Property="HorizontalContentAlignment" Value="Center"/>
                                    <Setter Property="BorderBrush" Value="#252F40"/>
                                    <Setter Property="BorderThickness" Value="0,0,1,1"/>
                                </Style>
                            </DataGridTextColumn.HeaderStyle>
                            <DataGridTextColumn.ElementStyle>
                                <Style TargetType="TextBlock">
                                    <Setter Property="TextAlignment" Value="Center"/>
                                    <Setter Property="VerticalAlignment" Value="Center"/>
                                </Style>
                            </DataGridTextColumn.ElementStyle>
                        </DataGridTextColumn>
                        <DataGridTextColumn Header="Status" Binding="{Binding Status}" Width="105" IsReadOnly="True">
                            <DataGridTextColumn.HeaderStyle>
                                <Style TargetType="DataGridColumnHeader">
                                    <Setter Property="Background" Value="#161D2B"/>
                                    <Setter Property="Foreground" Value="#9CA3AF"/>
                                    <Setter Property="FontWeight" Value="SemiBold"/>
                                    <Setter Property="FontSize" Value="12.5"/>
                                    <Setter Property="Height" Value="34"/>
                                    <Setter Property="HorizontalContentAlignment" Value="Center"/>
                                    <Setter Property="BorderBrush" Value="#252F40"/>
                                    <Setter Property="BorderThickness" Value="0,0,1,1"/>
                                </Style>
                            </DataGridTextColumn.HeaderStyle>
                            <DataGridTextColumn.ElementStyle>
                                <Style TargetType="TextBlock">
                                    <Setter Property="TextAlignment" Value="Center"/>
                                    <Setter Property="VerticalAlignment" Value="Center"/>
                                    <Setter Property="Foreground" Value="#F59E0B"/>
                                    <Setter Property="FontWeight" Value="SemiBold"/>
                                    <Style.Triggers>
                                        <DataTrigger Binding="{Binding Status}" Value="Online">
                                            <Setter Property="Foreground" Value="#34D399"/>
                                        </DataTrigger>
                                    </Style.Triggers>
                                </Style>
                            </DataGridTextColumn.ElementStyle>
                        </DataGridTextColumn>
                        <DataGridTemplateColumn Header="Display" Width="135">
                            <DataGridTemplateColumn.HeaderStyle>
                                <Style TargetType="DataGridColumnHeader">
                                    <Setter Property="Background" Value="#161D2B"/>
                                    <Setter Property="Foreground" Value="#9CA3AF"/>
                                    <Setter Property="FontWeight" Value="SemiBold"/>
                                    <Setter Property="FontSize" Value="12.5"/>
                                    <Setter Property="Height" Value="34"/>
                                    <Setter Property="HorizontalContentAlignment" Value="Center"/>
                                    <Setter Property="BorderBrush" Value="#252F40"/>
                                    <Setter Property="BorderThickness" Value="0,0,0,1"/>
                                </Style>
                            </DataGridTemplateColumn.HeaderStyle>
                            <DataGridTemplateColumn.CellTemplate>
                                <DataTemplate>
                                    <Border x:Name="DispBd" Background="Transparent" Height="34">
                                        <TextBlock x:Name="DispTxt" Text="{Binding Display}" Foreground="#6E7A8F"
                                                   HorizontalAlignment="Center" VerticalAlignment="Center" FontWeight="SemiBold"/>
                                    </Border>
                                    <DataTemplate.Triggers>
                                        <DataTrigger Binding="{Binding Display}" Value="Running">
                                            <Setter TargetName="DispBd" Property="Background" Value="#2DD4BF"/>
                                            <Setter TargetName="DispTxt" Property="Foreground" Value="#0A141A"/>
                                        </DataTrigger>
                                    </DataTemplate.Triggers>
                                </DataTemplate>
                            </DataGridTemplateColumn.CellTemplate>
                        </DataGridTemplateColumn>
                    </DataGrid.Columns>
                </DataGrid>
            </Border>

            <!-- Bottom Control Deck -->
            <Border Grid.Row="3" Style="{StaticResource CardBorder}" Padding="14,12">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="10"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="66"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="*"/>
                    </Grid.ColumnDefinitions>

                    <!-- Row 1: DISPLAY -->
                    <TextBlock Grid.Row="0" Grid.Column="0" Text="DISPLAY" Foreground="#8B949E" FontSize="11" FontWeight="SemiBold" VerticalAlignment="Center"/>
                    <Button x:Name="BtnSelectAll" Grid.Row="0" Grid.Column="1" Style="{StaticResource ActionButton}" Content="Select All"
                            ToolTip="Select all connected devices"/>
                    <Button x:Name="BtnClear" Grid.Row="0" Grid.Column="2" Style="{StaticResource ActionButton}" Content="Clear"
                            ToolTip="Uncheck all devices"/>
                    <Button x:Name="BtnMirror" Grid.Row="0" Grid.Column="3" Style="{StaticResource ActionButton}" Content="View Screen"
                            Background="#0EA571" BorderBrush="#0EA571" Foreground="#FFFFFF"
                            ToolTip="Start or stop mirroring selected devices"/>
                    <Button x:Name="BtnRefresh" Grid.Row="0" Grid.Column="4" Style="{StaticResource ActionButton}" Content="Refresh"
                            Background="#2F7CF6" BorderBrush="#2F7CF6" Foreground="#FFFFFF"
                            ToolTip="Rescan connected ADB devices"/>
                    <Button x:Name="BtnLinkWifi" Grid.Row="0" Grid.Column="5" Style="{StaticResource ActionButton}" Content="Link Wi-Fi"
                            Background="#14B8A6" BorderBrush="#14B8A6" Foreground="#FFFFFF" Margin="5,0,0,0"
                            ToolTip="Switch USB-connected phone to Wireless ADB (port 5555)"/>

                    <!-- Row 2: TOOLS -->
                    <TextBlock Grid.Row="2" Grid.Column="0" Text="TOOLS" Foreground="#8B949E" FontSize="11" FontWeight="SemiBold" VerticalAlignment="Center"/>
                    <Button x:Name="BtnUnlock" Grid.Row="2" Grid.Column="1" Style="{StaticResource ActionButton}" Content="Unlock Screen"
                            ToolTip="First set your unlock method using Set Lock"/>
                    <Button x:Name="BtnLockSetup" Grid.Row="2" Grid.Column="2" Style="{StaticResource ActionButton}" Content="Set Lock"
                            Background="#E11D48" BorderBrush="#E11D48" Foreground="#FFFFFF"
                            ToolTip="Configure Swipe, PIN, or Pattern unlock"/>
                    <Button x:Name="BtnWake" Grid.Row="2" Grid.Column="3" Style="{StaticResource ActionButton}" Content="Wake / Sleep"
                            ToolTip="Toggle phone power/screen state"/>
                    <Button x:Name="BtnShot" Grid.Row="2" Grid.Column="4" Style="{StaticResource ActionButton}" Content="Screenshot"
                            ToolTip="Save PNG screenshot(s) into screenshots/"/>
                    <Button x:Name="BtnDrawer" Grid.Row="2" Grid.Column="5" Style="{StaticResource ActionButton}" Content="Tools &gt;"
                            Margin="5,0,0,0" ToolTip="Open or close extra tools drawer"/>
                </Grid>
            </Border>
        </Grid>

        <!-- Collapsible Side Drawer -->
        <Border x:Name="DrawerPanel" Grid.Column="1" Style="{StaticResource CardBorder}" Margin="14,0,0,0" Padding="14" Visibility="Collapsed">
            <StackPanel>
                <TextBlock Text="EXTRA TOOLS" Foreground="#8B949E" FontSize="11" FontWeight="SemiBold" Margin="2,2,0,12"/>
                <Button x:Name="BtnApk" Style="{StaticResource ActionButton}" Content="Install APK..." Margin="0,0,0,10"
                        ToolTip="Install an APK onto all selected devices"/>
                <Button x:Name="BtnPush" Style="{StaticResource ActionButton}" Content="Push File..." Margin="0,0,0,10"
                        ToolTip="Copy a file to /sdcard/Download/"/>
                <Button x:Name="BtnFiles" Style="{StaticResource ActionButton}" Content="Browse Files..." Margin="0,0,0,10"
                        ToolTip="View, pull, or delete files in /sdcard/Download/"/>
                <Button x:Name="BtnMute" Style="{StaticResource ActionButton}" Content="Mute All" Margin="0,0,0,10"
                        ToolTip="Set media volume to 0 on selected devices"/>
                <Button x:Name="BtnDark" Style="{StaticResource ActionButton}" Content="Dark Mode" Margin="0,0,0,10"
                        ToolTip="Enable system dark mode on selected devices"/>
            </StackPanel>
        </Border>
    </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$win = [Windows.Markup.XamlReader]::Load($reader)
try { $win.Icon = New-AppIconSource } catch {}

$win.Add_SourceInitialized({
    $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper $win).Handle
    try { [DwmApi]::SetDarkTitleBar($hwnd) } catch {}
})

# Bind controls
$kpiTotal     = $win.FindName("KpiTotal")
$kpiOnline    = $win.FindName("KpiOnline")
$kpiMirrors   = $win.FindName("KpiMirrors")
$cmbQual      = $win.FindName("CmbQuality")
$chkScreenOff = $win.FindName("ChkScreenOff")
$chkOnTop     = $win.FindName("ChkOnTop")
$chkStayAwake = $win.FindName("ChkStayAwake")
$deviceGrid   = $win.FindName("DeviceGrid")
$drawerCol    = $win.FindName("DrawerCol")
$drawerPanel  = $win.FindName("DrawerPanel")
$btnSelectAll = $win.FindName("BtnSelectAll")
$btnClear     = $win.FindName("BtnClear")
$btnMirror    = $win.FindName("BtnMirror")
$btnRefresh   = $win.FindName("BtnRefresh")
$btnLinkWifi  = $win.FindName("BtnLinkWifi")
$btnUnlock    = $win.FindName("BtnUnlock")
$btnLockSetup = $win.FindName("BtnLockSetup")
$btnWake      = $win.FindName("BtnWake")
$btnShot      = $win.FindName("BtnShot")
$btnDrawer    = $win.FindName("BtnDrawer")
$btnApk       = $win.FindName("BtnApk")
$btnPush      = $win.FindName("BtnPush")
$btnFiles     = $win.FindName("BtnFiles")
$btnMute      = $win.FindName("BtnMute")
$btnDark      = $win.FindName("BtnDark")
$btnInfo      = $win.FindName("BtnInfo")

$btnInfo.Add_Click({
    [System.Windows.MessageBox]::Show(
        "AirADB`n`nLightweight Windows command center for ADB and scrcpy: wireless ADB linking, multi device mirroring, screen off control, unlock automation, screenshots, and file tools.`n`nLicense: PolyForm Noncommercial 1.0.0 (free for personal use; commercial use requires approval).`nDeveloper: osamatech786@gmail.com",
        "About AirADB"
    ) | Out-Null
})

# Restore settings
$cmbQual.SelectedIndex = [Math]::Min(2, [Math]::Max(0, [int]$cfg.qualityIndex))
$chkScreenOff.IsChecked = [bool]$cfg.screenOff
$chkOnTop.IsChecked     = [bool]$cfg.alwaysOnTop
$chkStayAwake.IsChecked = [bool]$cfg.stayAwake
$win.Topmost            = [bool]$cfg.alwaysOnTop

function Stop-ProcMap($map, [string]$serial) {
    if ($map.ContainsKey($serial) -and $map[$serial] -and -not $map[$serial].HasExited) {
        $map[$serial].Kill()
        $null = $map[$serial].WaitForExit(250)
    }
    $map.Remove($serial)
}

function Set-DeviceStayAwake($serials, [bool]$enabled, [switch]$NoRead) {
    $list = @($serials)
    if ($list.Count -eq 0) { return }
    if ($enabled) {
        if (-not $NoRead -and ([int64]$cfg.savedScreenOffTimeout -le 0 -or [int64]$cfg.savedScreenOffTimeout -ge 2147483647)) {
            $cur = ((adb -s $list[0] shell settings get system screen_off_timeout 2>$null) | Out-String).Trim()
            if ($cur -match '^\d+$' -and [int64]$cur -gt 0 -and [int64]$cur -lt 2147483647) {
                $cfg.savedScreenOffTimeout = [int64]$cur
                Save-Settings
            }
        }
        foreach ($s in $list) {
            Start-Process adb -ArgumentList @("-s", $s, "shell", "svc power stayon true; settings put system screen_off_timeout 2147483647") -WindowStyle Hidden
        }
    } else {
        $restore = if ([int64]$cfg.savedScreenOffTimeout -gt 0 -and [int64]$cfg.savedScreenOffTimeout -lt 2147483647) { [int64]$cfg.savedScreenOffTimeout } else { 30000 }
        foreach ($s in $list) {
            Start-Process adb -ArgumentList @("-s", $s, "shell", "svc power stayon false; settings put system screen_off_timeout $restore") -WindowStyle Hidden
        }
    }
}

function Start-MirrorSession([string]$serial) {
    Stop-ProcMap $screenOffProcs $serial
    $argsBase = switch ($cmbQual.SelectedIndex) {
        0 { @("-m", "1080", "-b", "4M") }
        1 { @("-m", "720",  "-b", "2M") }
        2 { @("-m", "480",  "-b", "1M") }
    }
    if ($chkScreenOff.IsChecked) { $argsBase += @("--turn-screen-off", "--keep-active", "--stay-awake") }
    elseif ($chkStayAwake.IsChecked) { $argsBase += @("--keep-active", "--stay-awake") }
    if ($chkOnTop.IsChecked)     { $argsBase += "--always-on-top" }
    try {
        $scrcpyProcs[$serial] = Start-Process scrcpy -ArgumentList (@("-s", $serial) + $argsBase) -PassThru -ErrorAction Stop
    } catch {
        [System.Windows.MessageBox]::Show("Failed to start scrcpy for ${serial}:`n$($_.Exception.Message)", "AirADB") | Out-Null
    }
}

$cmbQual.Add_SelectionChanged({ $cfg.qualityIndex = $cmbQual.SelectedIndex; Save-Settings })
$chkScreenOff.Add_Click({
    $cfg.screenOff = [bool]$chkScreenOff.IsChecked; Save-Settings
    foreach ($s in (Get-PickedSerials)) {
        $mirrorRunning = $scrcpyProcs.ContainsKey($s) -and -not $scrcpyProcs[$s].HasExited
        if ($mirrorRunning) {
            Stop-ProcMap $scrcpyProcs $s
            Start-MirrorSession $s
            if (-not $cfg.screenOff) { Start-Process adb -ArgumentList @("-s", $s, "shell", "input keyevent 224") -WindowStyle Hidden }
        } elseif ($cfg.screenOff) {
            Stop-ProcMap $screenOffProcs $s
            try {
                $screenOffProcs[$s] = Start-Process scrcpy -ArgumentList @("-s", $s, "--no-video", "--no-audio", "--no-window", "--turn-screen-off", "--keep-active") -PassThru -WindowStyle Hidden -ErrorAction Stop
            } catch {}
        } else {
            Stop-ProcMap $screenOffProcs $s
            Start-Process adb -ArgumentList @("-s", $s, "shell", "input keyevent 224") -WindowStyle Hidden
        }
    }
})
$chkOnTop.Add_Click({
    $cfg.alwaysOnTop = [bool]$chkOnTop.IsChecked
    $win.Topmost = $cfg.alwaysOnTop
    Save-Settings
})
$chkStayAwake.Add_Click({
    $cfg.stayAwake = [bool]$chkStayAwake.IsChecked; Save-Settings
    Set-DeviceStayAwake (Get-PickedSerials) $cfg.stayAwake
})

$deviceItems = New-Object System.Collections.ObjectModel.ObservableCollection[object]
$deviceGrid.ItemsSource = $deviceItems

function Get-PickedSerials {
    $list = @()
    foreach ($item in $deviceItems) {
        if ($item.Picked -and $item.Status -eq "Online") { $list += $item.Serial }
    }
    if ($list.Count -eq 0 -and $deviceGrid.SelectedItem -and $deviceGrid.SelectedItem.Status -eq "Online") {
        $list += $deviceGrid.SelectedItem.Serial
    }
    return $list
}

function Get-TargetSerials {
    $list = @(Get-PickedSerials)
    if ($list.Count -eq 0) {
        [System.Windows.MessageBox]::Show("Select at least one online device first.", "AirADB") | Out-Null
    }
    return $list
}

function Get-DeviceSignature {
    return ((adb devices 2>$null) | Where-Object { $_ -match "\S" -and $_ -notmatch "^List of devices" }) -join ";"
}

function Update-MirrorState {
    $alive = 0
    foreach ($k in @($scrcpyProcs.Keys)) {
        if ($scrcpyProcs[$k] -and -not $scrcpyProcs[$k].HasExited) { $alive++ }
        else { $scrcpyProcs.Remove($k) }
    }
    $kpiMirrors.Text = "$alive"
    $bc = New-Object System.Windows.Media.BrushConverter
    if ($alive -gt 0) {
        $btnMirror.Content = "Stop Screen"
        $btnMirror.Background = $bc.ConvertFromString("#E11D48")
        $btnMirror.BorderBrush = $bc.ConvertFromString("#E11D48")
    } else {
        $btnMirror.Content = "View Screen"
        $btnMirror.Background = $bc.ConvertFromString("#0EA571")
        $btnMirror.BorderBrush = $bc.ConvertFromString("#0EA571")
    }
}

function Refresh-Devices {
    foreach ($item in $deviceItems) {
        if ($item.Status -eq "Online") { $pickedMap[$item.Serial] = [bool]$item.Picked }
    }
    $deviceItems.Clear()
    $onlineCount = 0
    $lines = (adb devices -l 2>&1) | ForEach-Object { $_.ToString().Trim() } | Where-Object { $_ -match "^(\S+)\s+(device|offline|unauthorized|authorizing)\b" }
    foreach ($t in $lines) {
        $parts = $t -split "\s+"
        $s = $parts[0]
        $state = $parts[1]
        $model = if ($t -match "model:(\S+)") { $matches[1] -replace "_", " " } else { "Android" }
        if ($state -eq "device") {
            $onlineCount++
            $status = "Online"
            $ver = ((adb -s $s shell getprop ro.build.version.release 2>$null) | Out-String).Trim()
            if (-not $ver) { $ver = "-" }
            $batLine = (adb -s $s shell dumpsys battery 2>$null) | Select-String "level:"
            $bat = if ($batLine -match "level:\s*(\d+)") { "$($matches[1])%" } else { "-" }
        } else {
            $status = $state.Substring(0, 1).ToUpper() + $state.Substring(1)
            $ver = "-"; $bat = "-"
        }
        $disp = if ($scrcpyProcs.ContainsKey($s) -and -not $scrcpyProcs[$s].HasExited) { "Running" } else { "Stopped" }
        $isPicked = if ($status -ne "Online") { $false } elseif ($pickedMap.ContainsKey($s)) { $pickedMap[$s] } else { $true }
        [void]$deviceItems.Add([PSCustomObject]@{
            Picked = $isPicked; Serial = $s; Model = $model; Android = $ver
            Battery = $bat; Status = $status; Display = $disp
        })
    }
    $kpiTotal.Text  = "$($deviceItems.Count)"
    $kpiOnline.Text = "$onlineCount"
    $script:lastDevSig = Get-DeviceSignature
    Update-MirrorState
}

function Update-LockUI {
    $bc = New-Object System.Windows.Media.BrushConverter
    if ($cfg.unlockMode) {
        $btnUnlock.IsEnabled = $true
        $btnUnlock.ToolTip = "Wake phone and unlock ($($cfg.unlockMode))"
        $btnLockSetup.Content = "Lock: " + $cfg.unlockMode
        $btnLockSetup.Background = $bc.ConvertFromString("#22C55E")
        $btnLockSetup.BorderBrush = $bc.ConvertFromString("#22C55E")
    } else {
        $btnUnlock.IsEnabled = $false
        $btnUnlock.ToolTip = "First set your unlock method using Set Lock"
        $btnLockSetup.Content = "Set Lock"
        $btnLockSetup.Background = $bc.ConvertFromString("#E11D48")
        $btnLockSetup.BorderBrush = $bc.ConvertFromString("#E11D48")
    }
}

# Row 1 handlers
$btnSelectAll.Add_Click({
    foreach ($item in $deviceItems) { $item.Picked = $true }
    $deviceGrid.Items.Refresh()
})
$btnClear.Add_Click({
    foreach ($item in $deviceItems) { $item.Picked = $false }
    $deviceGrid.Items.Refresh()
})
$btnMirror.Add_Click({
    $targets = @(Get-TargetSerials)
    if ($targets.Count -eq 0) { return }
    $anyRunning = $false
    foreach ($s in $targets) {
        if ($scrcpyProcs.ContainsKey($s) -and -not $scrcpyProcs[$s].HasExited) { $anyRunning = $true }
    }
    if ($anyRunning) {
        foreach ($s in $targets) {
            Stop-ProcMap $scrcpyProcs $s
            if ($chkScreenOff.IsChecked) {
                try {
                    $screenOffProcs[$s] = Start-Process scrcpy -ArgumentList @("-s", $s, "--no-video", "--no-audio", "--no-window", "--turn-screen-off", "--keep-active") -PassThru -WindowStyle Hidden -ErrorAction Stop
                } catch {}
            }
        }
    } else {
        foreach ($s in $targets) {
            Start-MirrorSession $s
        }
    }
    Refresh-Devices
})
$btnRefresh.Add_Click({ adb start-server | Out-Null; Refresh-Devices })
$btnLinkWifi.Add_Click({
    $targets = @(Get-TargetSerials)
    if ($targets.Count -eq 0) { return }
    foreach ($s in $targets) {
        if ($s -match ':\d+$') {
            [System.Windows.MessageBox]::Show("$s is already connected over Wi-Fi.", "AirADB") | Out-Null
            continue
        }
        $ipText = (adb -s $s shell ip -f inet addr show wlan0 2>$null) | Out-String
        if ($ipText -notmatch "inet (\d+\.\d+\.\d+\.\d+)") {
            $ipText = (adb -s $s shell ip route 2>$null) | Where-Object { $_ -match "wlan\S+.*src (\d+\.\d+\.\d+\.\d+)" } | Select-Object -First 1 | Out-String
        }
        if ($ipText -match "(?:inet|src) (\d+\.\d+\.\d+\.\d+)") {
            $ip = $matches[1]
            $tcpOut = (adb -s $s tcpip 5555 2>&1) | Out-String
            if ($LASTEXITCODE -ne 0) {
                [System.Windows.MessageBox]::Show("Failed to enable TCP/IP on ${s}:`n$($tcpOut.Trim())", "AirADB") | Out-Null
                continue
            }
            Start-Sleep -Milliseconds 1200
            $connOut = (adb connect "$ip`:5555" 2>&1) | Out-String
            if ($LASTEXITCODE -eq 0 -and $connOut -match "connected to|already connected") {
                [System.Windows.MessageBox]::Show("Linked $ip`:5555. You can unplug USB now.", "AirADB") | Out-Null
            } else {
                [System.Windows.MessageBox]::Show("Could not connect to $ip`:5555.`n$($connOut.Trim())", "AirADB") | Out-Null
            }
        } else {
            [System.Windows.MessageBox]::Show("Could not find Wi-Fi IP on $s. Make sure Wi-Fi is on.", "AirADB") | Out-Null
        }
    }
    Refresh-Devices
})

# Row 2 handlers
$btnUnlock.Add_Click({
    $targets = @(Get-TargetSerials)
    if ($targets.Count -eq 0) { return }
    $patGrid = @{
        1 = @(260, 1160); 2 = @(540, 1160); 3 = @(820, 1160)
        4 = @(260, 1440); 5 = @(540, 1440); 6 = @(820, 1440)
        7 = @(260, 1720); 8 = @(540, 1720); 9 = @(820, 1720)
    }
    $coords = @()
    if ($cfg.unlockMode -eq "pattern" -and @($cfg.unlockPattern).Count -ge 2) {
        foreach ($dot in @($cfg.unlockPattern)) {
            $k = [int]$dot
            if (-not $patGrid.ContainsKey($k)) {
                [System.Windows.MessageBox]::Show("Invalid pattern dot '$dot' in settings.json (use 1 to 9).", "AirADB") | Out-Null
                return
            }
            $coords += ,$patGrid[$k]
        }
    }
    foreach ($s in $targets) {
        adb -s $s shell input keyevent KEYCODE_WAKEUP | Out-Null
        Start-Sleep -Milliseconds 350
        adb -s $s shell input swipe 540 1800 540 600 300 | Out-Null
        if ($cfg.unlockMode -eq "pin" -and $cfg.unlockPin) {
            Start-Sleep -Milliseconds 350
            adb -s $s shell input text $cfg.unlockPin | Out-Null
            adb -s $s shell input keyevent KEYCODE_ENTER | Out-Null
        } elseif ($coords.Count -ge 2) {
            Start-Sleep -Milliseconds 400
            $p0 = $coords[0]
            adb -s $s shell input motionevent DOWN $p0[0] $p0[1] | Out-Null
            for ($i = 1; $i -lt $coords.Count; $i++) {
                $p = $coords[$i]
                adb -s $s shell input motionevent MOVE $p[0] $p[1] | Out-Null
                Start-Sleep -Milliseconds 60
            }
            $pLast = $coords[-1]
            adb -s $s shell input motionevent UP $pLast[0] $pLast[1] | Out-Null
        }
    }
})

$btnLockSetup.Add_Click({
    [xml]$uxml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Unlock Setup" Width="320" Height="395"
        WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        Background="#0F131A" Foreground="#E6EDF3" FontFamily="Segoe UI">
    <Grid Margin="18">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
        </Grid.RowDefinitions>
        <StackPanel Grid.Row="0" Orientation="Horizontal" HorizontalAlignment="Center" Margin="0,0,0,14">
            <RadioButton x:Name="RbSwipe" Content="Swipe" Foreground="#E6EDF3" IsChecked="True" Margin="0,0,18,0" FontSize="13"/>
            <RadioButton x:Name="RbPin" Content="PIN" Foreground="#E6EDF3" Margin="0,0,18,0" FontSize="13"/>
            <RadioButton x:Name="RbPat" Content="Pattern" Foreground="#E6EDF3" FontSize="13"/>
        </StackPanel>

        <StackPanel x:Name="PanelSwipe" Grid.Row="1" VerticalAlignment="Top" Margin="0,12,0,0">
            <TextBlock Text="Swipe up to unlock devices without PIN or pattern." Foreground="#8B949E" TextWrapping="Wrap" Margin="0,0,0,16"/>
            <Button x:Name="BSaveSwipe" Content="Save Swipe Unlock" Height="38" Background="#0EA571" Foreground="#FFFFFF" FontWeight="SemiBold" BorderThickness="0" Cursor="Hand"/>
        </StackPanel>

        <StackPanel x:Name="PanelPin" Grid.Row="1" Visibility="Collapsed">
            <TextBlock x:Name="LblPin" Text="PIN: " Foreground="#2DD4BF" FontSize="14" FontWeight="SemiBold" Margin="0,0,0,10"/>
            <UniformGrid x:Name="PinGrid" Columns="3" Rows="4" Width="210" Height="190" Margin="0,0,0,14"/>
            <Button x:Name="BSavePin" Content="Save PIN" Height="36" Background="#0EA571" Foreground="#FFFFFF" FontWeight="SemiBold" BorderThickness="0" Cursor="Hand"/>
        </StackPanel>

        <StackPanel x:Name="PanelPat" Grid.Row="1" Visibility="Collapsed">
            <TextBlock x:Name="LblPat" Text="Pattern: (tap dots in order)" Foreground="#2DD4BF" FontSize="13" FontWeight="SemiBold" Margin="0,0,0,10"/>
            <UniformGrid x:Name="PatGrid" Columns="3" Rows="3" Width="210" Height="175" Margin="0,0,0,14"/>
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="90"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <Button x:Name="BClrPat" Grid.Column="0" Content="Clear" Height="36" Margin="0,0,8,0" Background="#202838" Foreground="#E6EDF3" BorderThickness="0" Cursor="Hand"/>
                <Button x:Name="BSavePat" Grid.Column="1" Content="Save Pattern" Height="36" Background="#0EA571" Foreground="#FFFFFF" FontWeight="SemiBold" BorderThickness="0" Cursor="Hand"/>
            </Grid>
        </StackPanel>
    </Grid>
</Window>
"@
    $uw = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $uxml))
    $uw.Owner = $win
    $uw.Add_SourceInitialized({
        try { [DwmApi]::SetDarkTitleBar((New-Object System.Windows.Interop.WindowInteropHelper $uw).Handle) } catch {}
    })

    $rbSwipe = $uw.FindName("RbSwipe"); $rbPin = $uw.FindName("RbPin"); $rbPat = $uw.FindName("RbPat")
    $pSwipe  = $uw.FindName("PanelSwipe"); $pPin = $uw.FindName("PanelPin"); $pPat = $uw.FindName("PanelPat")
    $bc = New-Object System.Windows.Media.BrushConverter

    $switch = {
        $pSwipe.Visibility = if ($rbSwipe.IsChecked) { "Visible" } else { "Collapsed" }
        $pPin.Visibility   = if ($rbPin.IsChecked)   { "Visible" } else { "Collapsed" }
        $pPat.Visibility   = if ($rbPat.IsChecked)   { "Visible" } else { "Collapsed" }
    }
    $rbSwipe.Add_Checked($switch); $rbPin.Add_Checked($switch); $rbPat.Add_Checked($switch)
    if ($cfg.unlockMode -eq "pin") { $rbPin.IsChecked = $true }
    elseif ($cfg.unlockMode -eq "pattern") { $rbPat.IsChecked = $true }
    else { $rbSwipe.IsChecked = $true }
    & $switch

    $uw.FindName("BSaveSwipe").Add_Click({ $cfg.unlockMode = "swipe"; Save-Settings; Update-LockUI; $uw.Close() })

    $script:tmpPin = [string]$cfg.unlockPin
    $lblPin = $uw.FindName("LblPin")
    $lblPin.Text = "PIN: " + ("*" * $script:tmpPin.Length)
    $pinGrid = $uw.FindName("PinGrid")
    foreach ($k in @("1","2","3","4","5","6","7","8","9","C","0","<")) {
        $kb = New-Object System.Windows.Controls.Button
        $kb.Content = $k; $kb.Tag = $k; $kb.Margin = "4"; $kb.FontSize = 14; $kb.FontWeight = "SemiBold"
        $kb.Background = $bc.ConvertFromString("#1B2230"); $kb.Foreground = $bc.ConvertFromString("#E6EDF3")
        $kb.BorderBrush = $bc.ConvertFromString("#2E3A4E"); $kb.Cursor = "Hand"
        $kb.Add_Click({ param($s)
            if ($s.Tag -eq "C") { $script:tmpPin = "" }
            elseif ($s.Tag -eq "<") { if ($script:tmpPin.Length -gt 0) { $script:tmpPin = $script:tmpPin.Substring(0, $script:tmpPin.Length - 1) } }
            else { $script:tmpPin += $s.Tag }
            $lblPin.Text = "PIN: " + ("*" * $script:tmpPin.Length)
        })
        [void]$pinGrid.Children.Add($kb)
    }
    $uw.FindName("BSavePin").Add_Click({
        if ($script:tmpPin.Length -lt 4) {
            [System.Windows.MessageBox]::Show("Enter at least 4 digits for the PIN.", "AirADB") | Out-Null
            return
        }
        $cfg.unlockMode = "pin"; $cfg.unlockPin = $script:tmpPin; Save-Settings; Update-LockUI; $uw.Close()
    })

    $script:patSeq = @(); $dotBtns = @()
    $lblPat = $uw.FindName("LblPat")
    $patGridCtrl = $uw.FindName("PatGrid")
    for ($n = 1; $n -le 9; $n++) {
        $db = New-Object System.Windows.Controls.Button
        $db.Content = "$n"; $db.Tag = $n; $db.Margin = "5"; $db.FontSize = 14; $db.FontWeight = "Bold"
        $db.Background = $bc.ConvertFromString("#1B2230"); $db.Foreground = $bc.ConvertFromString("#E6EDF3")
        $db.BorderBrush = $bc.ConvertFromString("#2E3A4E"); $db.Cursor = "Hand"
        $db.Add_Click({ param($s)
            $num = [int]$s.Tag
            if ($script:patSeq -notcontains $num) {
                $script:patSeq += $num
                $s.Background = $bc.ConvertFromString("#2DD4BF")
                $s.Foreground = $bc.ConvertFromString("#0A141A")
                $lblPat.Text = "Pattern: " + ($script:patSeq -join " -> ")
            }
        })
        $dotBtns += $db; [void]$patGridCtrl.Children.Add($db)
    }
    foreach ($n in @($cfg.unlockPattern)) {
        $idx = [int]$n
        if ($idx -ge 1 -and $idx -le 9 -and $script:patSeq -notcontains $idx) {
            $script:patSeq += $idx
            $dotBtns[$idx - 1].Background = $bc.ConvertFromString("#2DD4BF")
            $dotBtns[$idx - 1].Foreground = $bc.ConvertFromString("#0A141A")
        }
    }
    if ($script:patSeq.Count -gt 0) { $lblPat.Text = "Pattern: " + ($script:patSeq -join " -> ") }
    $uw.FindName("BClrPat").Add_Click({
        $script:patSeq = @(); $lblPat.Text = "Pattern: (tap dots in order)"
        foreach ($b in $dotBtns) { $b.Background = $bc.ConvertFromString("#1B2230"); $b.Foreground = $bc.ConvertFromString("#E6EDF3") }
    })
    $uw.FindName("BSavePat").Add_Click({
        if ($script:patSeq.Count -lt 2) {
            [System.Windows.MessageBox]::Show("Select at least 2 dots for the pattern.", "AirADB") | Out-Null
            return
        }
        $cfg.unlockMode = "pattern"; $cfg.unlockPattern = $script:patSeq; Save-Settings; Update-LockUI; $uw.Close()
    })

    [void]$uw.ShowDialog()
})

$btnWake.Add_Click({
    $targets = @(Get-TargetSerials)
    if ($targets.Count -eq 0) { return }
    foreach ($s in $targets) { adb -s $s shell input keyevent KEYCODE_POWER | Out-Null }
})
$btnShot.Add_Click({
    $targets = @(Get-TargetSerials)
    if ($targets.Count -eq 0) { return }
    $shotDir = Join-Path (Split-Path $PSScriptRoot) "screenshots"
    New-Item -ItemType Directory -Path $shotDir -Force | Out-Null
    $saved = 0; $failed = @()
    foreach ($s in $targets) {
        $safeS = $s -replace '[:\\/*?"<>|]', '_'
        $f = Join-Path $shotDir ("screenshot_" + $safeS + "_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".png")
        cmd /c "adb -s $s exec-out screencap -p > `"$f`""
        if ($LASTEXITCODE -eq 0 -and (Test-Path $f) -and (Get-Item $f).Length -gt 0) {
            $saved++
        } else {
            if (Test-Path $f) { Remove-Item $f -Force -ErrorAction SilentlyContinue }
            $failed += $s
        }
    }
    $msg = if ($failed.Count -eq 0) { "Saved $saved screenshot(s) to $shotDir" } else { "Saved $saved screenshot(s). Failed for: $($failed -join ', ')" }
    [System.Windows.MessageBox]::Show($msg, "AirADB") | Out-Null
})

$script:drawerOpen = $false
$btnDrawer.Add_Click({
    $script:drawerOpen = -not $script:drawerOpen
    if ($script:drawerOpen) {
        $drawerPanel.Visibility = "Visible"
        $drawerCol.Width = [System.Windows.GridLength]::new(195)
        $win.Width = 1155
        $btnDrawer.Content = "< Tools"
    } else {
        $drawerPanel.Visibility = "Collapsed"
        $drawerCol.Width = [System.Windows.GridLength]::new(0)
        $win.Width = 960
        $btnDrawer.Content = "Tools >"
    }
})

# Drawer handlers
$btnApk.Add_Click({
    $targets = @(Get-TargetSerials)
    if ($targets.Count -eq 0) { return }
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = "APK Files (*.apk)|*.apk"
    if ($dlg.ShowDialog()) {
        $failed = @()
        foreach ($s in $targets) {
            $out = (adb -s $s install -r $dlg.FileName 2>&1) | Out-String
            if ($LASTEXITCODE -ne 0 -or $out -match "Failure") { $failed += "${s}: $($out.Trim())" }
        }
        $msg = if ($failed.Count -eq 0) { "APK installed on selected device(s)." } else { "APK install failed:`n" + ($failed -join "`n") }
        [System.Windows.MessageBox]::Show($msg, "AirADB") | Out-Null
    }
})
$btnPush.Add_Click({
    $targets = @(Get-TargetSerials)
    if ($targets.Count -eq 0) { return }
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    if ($dlg.ShowDialog()) {
        $failed = @()
        foreach ($s in $targets) {
            $out = (adb -s $s push $dlg.FileName /sdcard/Download/ 2>&1) | Out-String
            if ($LASTEXITCODE -ne 0) { $failed += "${s}: $($out.Trim())" }
        }
        $msg = if ($failed.Count -eq 0) { "Pushed to /sdcard/Download/" } else { "Push failed:`n" + ($failed -join "`n") }
        [System.Windows.MessageBox]::Show($msg, "AirADB") | Out-Null
    }
})
$btnFiles.Add_Click({
    $s = (Get-TargetSerials | Select-Object -First 1)
    if (-not $s) { return }
    $safeTitle = [System.Security.SecurityElement]::Escape($s)
    [xml]$fxml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Files (/sdcard/Download) - $safeTitle" Width="460" Height="380"
        WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        Background="#0F131A" Foreground="#E6EDF3" FontFamily="Segoe UI">
    <Grid Margin="16">
        <Grid.RowDefinitions>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <ListBox x:Name="FileList" Grid.Row="0" Background="#141A24" Foreground="#E6EDF3" BorderBrush="#252F40" Margin="0,0,0,12"/>
        <StackPanel Grid.Row="1" Orientation="Horizontal">
            <Button x:Name="BPull" Content="Pull to Laptop" Width="130" Height="34" Background="#0EA571" Foreground="#FFFFFF" FontWeight="SemiBold" BorderThickness="0" Margin="0,0,10,0" Cursor="Hand"/>
            <Button x:Name="BDel" Content="Delete" Width="95" Height="34" Background="#E11D48" Foreground="#FFFFFF" FontWeight="SemiBold" BorderThickness="0" Cursor="Hand"/>
        </StackPanel>
    </Grid>
</Window>
"@
    $fw = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $fxml))
    $fw.Owner = $win
    $fw.Add_SourceInitialized({
        try { [DwmApi]::SetDarkTitleBar((New-Object System.Windows.Interop.WindowInteropHelper $fw).Handle) } catch {}
    })
    $lb = $fw.FindName("FileList")
    $lsOut = adb -s $s shell ls -1 /sdcard/Download/ 2>$null
    if ($LASTEXITCODE -eq 0) {
        foreach ($item in $lsOut) {
            if ($item.Trim()) { [void]$lb.Items.Add($item.Trim()) }
        }
    }
    $fw.FindName("BPull").Add_Click({
        if ($lb.SelectedItem) {
            $dlDir = Join-Path (Split-Path $PSScriptRoot) "downloads"
            New-Item -ItemType Directory -Path $dlDir -Force | Out-Null
            $out = (adb -s $s pull "/sdcard/Download/$($lb.SelectedItem)" $dlDir 2>&1) | Out-String
            if ($LASTEXITCODE -eq 0) {
                [System.Windows.MessageBox]::Show("Pulled to $dlDir", "AirADB") | Out-Null
            } else {
                [System.Windows.MessageBox]::Show("Pull failed:`n$($out.Trim())", "AirADB") | Out-Null
            }
        }
    })
    $fw.FindName("BDel").Add_Click({
        if ($lb.SelectedItem) {
            $qPath = "'" + ("/sdcard/Download/$($lb.SelectedItem)" -replace "'", "'\''") + "'"
            $out = (adb -s $s shell "rm -f $qPath" 2>&1) | Out-String
            if ($LASTEXITCODE -eq 0) {
                [void]$lb.Items.Remove($lb.SelectedItem)
            } else {
                [System.Windows.MessageBox]::Show("Delete failed:`n$($out.Trim())", "AirADB") | Out-Null
            }
        }
    })
    [void]$fw.ShowDialog()
})
$btnMute.Add_Click({
    $targets = @(Get-TargetSerials)
    if ($targets.Count -eq 0) { return }
    foreach ($s in $targets) { adb -s $s shell cmd media_session volume --set 0 | Out-Null }
})
$btnDark.Add_Click({
    $targets = @(Get-TargetSerials)
    if ($targets.Count -eq 0) { return }
    foreach ($s in $targets) { adb -s $s shell cmd uimode night yes | Out-Null }
})

if (-not (Get-Command adb -ErrorAction SilentlyContinue)) {
    [System.Windows.MessageBox]::Show("Missing 'adb' in PATH. Install scrcpy (includes adb) and restart AirADB.", "AirADB") | Out-Null
    return
}
if (-not (Get-Command scrcpy -ErrorAction SilentlyContinue)) {
    [System.Windows.MessageBox]::Show("Missing 'scrcpy' in PATH. Screen mirroring will not work until scrcpy is installed.", "AirADB") | Out-Null
}

Update-LockUI
Refresh-Devices
if ($cfg.stayAwake) { Set-DeviceStayAwake (Get-PickedSerials) $true -NoRead }
$win.Add_Closing({
    foreach ($k in @($screenOffProcs.Keys)) {
        Stop-ProcMap $screenOffProcs $k
        Start-Process adb -ArgumentList @("-s", $k, "shell", "input keyevent 224") -WindowStyle Hidden
    }
})

# Auto refresh when enabled in settings.json
if ($cfg.autoRefreshEnabled) {
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromSeconds([Math]::Max(1, [int]$cfg.autoRefreshSeconds))
    $timer.Add_Tick({
        $sig = Get-DeviceSignature
        $alive = 0
        foreach ($k in @($scrcpyProcs.Keys)) {
            if ($scrcpyProcs[$k] -and -not $scrcpyProcs[$k].HasExited) { $alive++ }
        }
        if ($sig -ne $script:lastDevSig -or "$alive" -ne $kpiMirrors.Text) {
            $script:lastDevSig = $sig
            Refresh-Devices
        }
    })
    $timer.Start()
}
Save-Settings

[void]$win.ShowDialog()
