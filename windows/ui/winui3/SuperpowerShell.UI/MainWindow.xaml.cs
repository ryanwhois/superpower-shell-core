using System;
using System.Collections.Generic;
using System.Linq;
using System.IO;
using System.Threading;
using System.Globalization;
using Microsoft.UI.Input;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Windows.System;
using Windows.Storage;
using SuperpowerShell.Monitoring;
using SuperpowerShell.UI.Models;
using SuperpowerShell.UI.Services;
using Windows.ApplicationModel.DataTransfer;

namespace SuperpowerShell.UI;

public sealed partial class MainWindow : Window
{
	private readonly IMonitoringService _monitoring;
	private readonly SpsBridge _bridge;
	private readonly DispatcherTimer _clockTimer;
	private readonly Dictionary<string, Control> _parameterInputs = new(StringComparer.OrdinalIgnoreCase);
	private readonly Dictionary<string, Button> _categoryPills = new(StringComparer.OrdinalIgnoreCase);
	private readonly Dictionary<string, Button> _recentCommandPills = new(StringComparer.OrdinalIgnoreCase);
	private readonly Dictionary<string, Button> _pinnedCommandPills = new(StringComparer.OrdinalIgnoreCase);
	private readonly Dictionary<string, int> _categoryCounts = new(StringComparer.OrdinalIgnoreCase);
	private readonly List<SpsRunHistoryItem> _history = new();
	private readonly List<string> _recentCommands = new();
	private readonly List<string> _pinnedCommands = new();
	private const int MaxHistoryItems = 200;
	private const int MaxRecentCommands = 6;
	private const int MaxPinnedCommands = 12;
	private const double NarrowLayoutBreakpoint = 900;
	private const string AllCategoriesFilter = "All Categories";
	private const string PinnedCommandsStorageKey = "SpsPinnedCommandsV1";
	private readonly string _systemProfileMeta;

	private IList<SpsCommand> _allCommands = Array.Empty<SpsCommand>();
	private string _selectedCategoryFilter = AllCategoriesFilter;
	private SpsCommand? _selectedCommand;
	private CancellationTokenSource? _runCancellationTokenSource;
	private bool _isBusy;
	private bool _isCategorySelectionSync;
	private bool _hasLoaded;
	private bool _selectingCatalogDefault;
	private readonly WorkbenchUsage _usage = new(Environment.GetEnvironmentVariable("SPS_UI_USAGE_DIRECTORY") ?? Path.Combine(UiMonitoringConfiguration.LogDirectoryPath, "usage"));
	private bool _inputsAreValid = true;
	private bool _buildingParameterForm;
	private ComboBox? _setSelector;
	private string? SelectedParameterSet => _setSelector?.SelectedItem is ComboBoxItem { Tag: string name } ? name : null;
	private string _commandPreview = string.Empty;
	private SpsRunHistoryItem? _displayedRun;
	private CommandSortMode _sortMode = CommandSortMode.Name;

	public MainWindow(IMonitoringService monitoring, string debugLogPath)
	{
		ArgumentNullException.ThrowIfNull(monitoring);
		ArgumentException.ThrowIfNullOrWhiteSpace(debugLogPath);

		_monitoring = monitoring;
		_bridge = new SpsBridge(monitoring, debugLogPath);
		InitializeComponent();
		Title = $"Superpower Shell v{typeof(MainWindow).Assembly.GetName().Version!.ToString(3)}";
		_systemProfileMeta = GetUserProfileMetaLabel();
		ProfileText.Text = GetUserProfileLabel();
		UpdateClockText();
		_clockTimer = new DispatcherTimer();
		_clockTimer.Interval = TimeSpan.FromSeconds(1);
		_clockTimer.Tick += ClockTimer_Tick;
		_clockTimer.Start();
		LoadPinnedCommands();
		UpdateProfileState("Ready");
		UpdateFilterClearVisibility();
		UpdateFavoriteCommandButtonState();
		SortCombo.SelectedIndex = 0;
		Closed += MainWindow_Closed;
		Activated += MainWindow_Activated;
	}

	private async void MainWindow_Activated(object sender, WindowActivatedEventArgs args)
	{
		if (_hasLoaded)
		{
			return;
		}

		_hasLoaded = true;
		ProfileText.Text = GetUserProfileLabel();
		UpdateProfileState("Loaded");
		UpdateClockText();
		InvocationText.Text = _bridge.InvocationSummary;
		HistoryList.ItemsSource = _history;
		_monitoring.AddBreadcrumb("ui.lifecycle", "Main window activated.");
		await RefreshLogTailAsync(announce: false);
		await RefreshCatalogAsync();
	}

	private void RootGrid_SizeChanged(object sender, SizeChangedEventArgs args)
	{
		ApplyResponsiveLayout(args.NewSize.Width < NarrowLayoutBreakpoint);
	}

	private void ApplyResponsiveLayout(bool useNarrowLayout)
	{
		UserProfilePanel.Visibility = RootGrid.ActualWidth < 1180 ? Visibility.Collapsed : Visibility.Visible;
		QuickAccessExpander.Visibility = useNarrowLayout ? Visibility.Collapsed : Visibility.Visible;
		if (useNarrowLayout)
		{
			RootGrid.Padding = new Thickness(12);
			HeaderSubtitle.Visibility = Visibility.Collapsed;
			HeaderText.FontSize = 24;
			HeaderCommandBar.DefaultLabelPosition = CommandBarDefaultLabelPosition.Collapsed;
			BrowserColumn.Width = new GridLength(1, GridUnitType.Star);
			PaneSeparatorColumn.Width = new GridLength(0);
			WorkspaceColumn.Width = new GridLength(0);
			BrowserRow.Height = new GridLength(Math.Clamp(RootGrid.ActualHeight * 0.30, 180, 230));
			PaneSeparatorRow.Height = new GridLength(12);
			WorkspaceRow.Height = new GridLength(1, GridUnitType.Star);
			Grid.SetRow(BrowserPane, 0);
			Grid.SetColumn(BrowserPane, 0);
			Grid.SetRow(WorkspacePane, 2);
			Grid.SetColumn(WorkspacePane, 0);
			return;
		}

		RootGrid.Padding = new Thickness(12, 8, 12, 10);
		HeaderSubtitle.Visibility = Visibility.Visible;
		HeaderText.FontSize = 24;
		HeaderCommandBar.DefaultLabelPosition = CommandBarDefaultLabelPosition.Right;
		BrowserColumn.Width = new GridLength(320);
		PaneSeparatorColumn.Width = new GridLength(10);
		WorkspaceColumn.Width = new GridLength(1, GridUnitType.Star);
		BrowserRow.Height = new GridLength(1, GridUnitType.Star);
		PaneSeparatorRow.Height = new GridLength(0);
		WorkspaceRow.Height = new GridLength(0);
		Grid.SetRow(BrowserPane, 0);
		Grid.SetColumn(BrowserPane, 0);
		Grid.SetRow(WorkspacePane, 0);
		Grid.SetColumn(WorkspacePane, 2);
	}

	private async Task RefreshCatalogAsync()
	{
		if (_isBusy)
		{
			return;
		}

		SetBusyState(true, "Refreshing command catalog...");

		try
		{
			var status = await _bridge.GetStatusAsync();
			if (status is not null)
			{
				StatusText.Text = $"SPS Backend v{status.Version ?? "unknown"}";
			}
			else
			{
				StatusText.Text = "Superpower Shell UI (legacy mode)";
			}

			if (_displayedRun is null) InvocationText.Text = _bridge.InvocationSummary;

			var commands = await _bridge.GetCommandsAsync();
			_allCommands = commands
				.OrderBy(c => c.Category, StringComparer.OrdinalIgnoreCase)
				.ThenBy(c => c.DisplayTitle, StringComparer.OrdinalIgnoreCase)
				.ToArray();

			_monitoring.AddBreadcrumb(
				"sps.catalog",
				"Command catalog refreshed.",
				properties: new Dictionary<string, string?>
				{
					["command_count"] = _allCommands.Count.ToString()
				});

			PopulateCategories(_allCommands);
			UpdateRecentCommands();
			UpdatePinnedCommands();
			ApplyFilter();
			if (CommandList.Items.Count > 0)
			{
				_selectingCatalogDefault = true;
				try { CommandList.SelectedIndex = 0; }
				finally { _selectingCatalogDefault = false; }
			}
		}
		catch (OperationCanceledException)
		{
			_monitoring.AddBreadcrumb("sps.catalog", "Command catalog refresh cancelled.", MonitoringLevel.Warning);
			StatusText.Text = "Operation cancelled";
			ShowOperation("Connection Cancelled", "Command catalog refresh was cancelled.", InfoBarSeverity.Warning);
		}
		catch (Exception ex)
		{
			_monitoring.CaptureException(ex, "catalog.refresh");
			StatusText.Text = "Unable to connect to SPS";
			_displayedRun = null;
			OutputTextBox.Text = ex.Message;
			ErrorTextBox.Text = ex.ToString();
			ShowOperation("Connection Failure", ex.Message, InfoBarSeverity.Error);
		}
		finally
		{
			SetBusyState(false);
		}
	}

	private void PopulateCategories(IEnumerable<SpsCommand> commands)
	{
		var selectedCategory = CategoryCombo.SelectedItem as string;
		var preferredCategory = string.IsNullOrWhiteSpace(selectedCategory)
			? _selectedCategoryFilter
			: selectedCategory;

		_categoryCounts.Clear();
		foreach (var command in commands)
		{
			var category = string.IsNullOrWhiteSpace(command.Category) ? "Uncategorized" : command.CategoryTitle;
			_categoryCounts[category] = _categoryCounts.TryGetValue(category, out var count) ? count + 1 : 1;
		}

		var categories = commands
			.Select(c => string.IsNullOrWhiteSpace(c.Category) ? "Uncategorized" : c.CategoryTitle)
			.Distinct(StringComparer.OrdinalIgnoreCase)
			.OrderBy(c => c, StringComparer.OrdinalIgnoreCase)
			.ToList();

		_isCategorySelectionSync = true;
		CategoryCombo.ItemsSource = null;
		var allItems = new List<string> { "All Categories" };
		allItems.AddRange(categories);
		CategoryCombo.ItemsSource = allItems;
		CategoryPills.Items.Clear();
		_categoryPills.Clear();
		foreach (var category in allItems)
		{
			var pill = new Button
			{
				Content = string.Equals(category, AllCategoriesFilter, StringComparison.OrdinalIgnoreCase)
					? $"{category} ({_allCommands.Count})"
					: $"{category} ({(_categoryCounts.TryGetValue(category, out var value) ? value : 0)})",
				Tag = category,
				Style = (Style)Application.Current.Resources["CategoryPillButtonStyle"],
				MinHeight = 28,
				HorizontalAlignment = HorizontalAlignment.Left
			};
			AutomationProperties.SetName(pill, $"Filter by {category}");
			AutomationProperties.SetHelpText(pill, $"Show only commands from {category}.");
			pill.Click += CategoryPill_Click;
			_categoryPills[category] = pill;
			CategoryPills.Items.Add(pill);
		}

		var availableSelection = allItems.FirstOrDefault(c =>
			string.Equals(c, preferredCategory, StringComparison.OrdinalIgnoreCase)) ?? AllCategoriesFilter;
		_selectedCategoryFilter = availableSelection;
		CategoryCombo.SelectedItem = allItems.Contains(availableSelection, StringComparer.OrdinalIgnoreCase)
			? availableSelection
			: "All Categories";
		CategoryCountText.Text = categories.Count == 0
			? "0 categories"
			: $"{categories.Count} categor{(categories.Count == 1 ? "y" : "ies")}";
		ApplyCategorySelectionState();
		_isCategorySelectionSync = false;
	}

	private void ApplyFilter()
	{
		var category = CategoryCombo.SelectedItem as string ?? _selectedCategoryFilter;
		var query = SearchBox.Text?.Trim() ?? string.Empty;
		if (!string.IsNullOrWhiteSpace(category) &&
			!string.Equals(category, AllCategoriesFilter, StringComparison.OrdinalIgnoreCase))
		{
			_selectedCategoryFilter = category;
		}

		var filtered = _allCommands.Where(c =>
		{
			var matchesCategory = category == null ||
								 string.IsNullOrWhiteSpace(category) ||
								 category == "All Categories" ||
								 string.Equals(c.CategoryTitle, category, StringComparison.OrdinalIgnoreCase) ||
								 (string.Equals(category, "Uncategorized", StringComparison.OrdinalIgnoreCase) &&
								  string.IsNullOrWhiteSpace(c.Category));
			var matchesQuery = string.IsNullOrWhiteSpace(query) ||
							   c.DisplayTitle.Contains(query, StringComparison.OrdinalIgnoreCase) ||
							   c.Name.Contains(query, StringComparison.OrdinalIgnoreCase) ||
							   c.Category.Contains(query, StringComparison.OrdinalIgnoreCase) ||
							   c.Synopsis.Contains(query, StringComparison.OrdinalIgnoreCase) ||
							   c.RelativePath.Contains(query, StringComparison.OrdinalIgnoreCase);
			return matchesCategory && matchesQuery;
		});

		var ordered = _sortMode == CommandSortMode.Category
			? filtered.OrderBy(c => c.Category, StringComparer.OrdinalIgnoreCase)
				.ThenBy(c => c.DisplayTitle, StringComparer.OrdinalIgnoreCase)
			: filtered.OrderBy(c => c.DisplayTitle, StringComparer.OrdinalIgnoreCase)
				.ThenBy(c => c.Category, StringComparer.OrdinalIgnoreCase);
		var sorted = ordered.ToList();

		CommandList.ItemsSource = sorted;
		CommandCountText.Text = $"{sorted.Count} of {_allCommands.Count} commands";
		var hasAnyFilter = !string.IsNullOrWhiteSpace(query) ||
						   !string.Equals(category, AllCategoriesFilter, StringComparison.OrdinalIgnoreCase);
		NoResultsText.Text = hasAnyFilter
			? $"No commands for “{category}” with the text \"{query}\"."
			: "No commands found.";
		NoResultsText.Visibility = sorted.Count == 0
			? Visibility.Visible
			: Visibility.Collapsed;

		UpdateFilterClearVisibility();
		if (sorted.Count == 0)
		{
			CommandList.SelectedItem = null;
		}
	}

	private void UpdateRecentCommands()
	{
		RecentCommandPills.Items.Clear();
		_recentCommandPills.Clear();
		NoRecentCommandsText.Visibility = _recentCommands.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
		RecentCommandHeaderText.Text = _recentCommands.Count == 0
			? "No recent"
			: $"Recent Commands ({_recentCommands.Count})";

		foreach (var commandName in _recentCommands)
		{
			var button = new Button
			{
				Content = SpsCommand.TitleFor(commandName),
				Tag = commandName,
				Style = (Style)Application.Current.Resources["CategoryPillButtonStyle"],
				MinHeight = 28,
				HorizontalAlignment = HorizontalAlignment.Left,
				IsEnabled = _allCommands.Any(c => string.Equals(c.Name, commandName, StringComparison.OrdinalIgnoreCase))
			};
			AutomationProperties.SetName(button, $"Select command {SpsCommand.TitleFor(commandName)}");
			AutomationProperties.SetHelpText(button, "Quick open this command from recent runs.");
			button.Click += RecentCommandPill_Click;
			_recentCommandPills[commandName] = button;
			RecentCommandPills.Items.Add(button);
		}
	}

	private void UpdatePinnedCommands()
	{
		PinnedCommandPills.Items.Clear();
		_pinnedCommandPills.Clear();
		NoPinnedCommandsText.Visibility = _pinnedCommands.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
		PinnedCommandHeaderText.Text = _pinnedCommands.Count == 0
			? "Pinned Commands (0)"
			: $"Pinned Commands ({_pinnedCommands.Count})";
		ClearPinnedButton.Visibility = _pinnedCommands.Count == 0 ? Visibility.Collapsed : Visibility.Visible;

		foreach (var commandName in _pinnedCommands)
		{
			var isAvailable = _allCommands.Any(c => string.Equals(c.Name, commandName, StringComparison.OrdinalIgnoreCase));
			var button = new Button
			{
				Content = SpsCommand.TitleFor(commandName),
				Tag = commandName,
				Style = (Style)Application.Current.Resources["CategoryPillButtonStyle"],
				MinHeight = 28,
				HorizontalAlignment = HorizontalAlignment.Left,
				IsEnabled = isAvailable
			};
			button.Loaded += (_, _) =>
			{
				if (isAvailable)
				{
					return;
				}

				button.Opacity = 0.6;
			};
			AutomationProperties.SetName(button, $"Open pinned command {SpsCommand.TitleFor(commandName)}");
			AutomationProperties.SetHelpText(button, "Quick open this pinned command.");
			button.Click += PinnedCommandPill_Click;
			_pinnedCommandPills[commandName] = button;
			PinnedCommandPills.Items.Add(button);
		}
	}

	private void TogglePinnedCommand(string commandName)
	{
		if (string.IsNullOrWhiteSpace(commandName))
		{
			return;
		}

		if (TryFindCommandIndex(_pinnedCommands, commandName) is int existingIndex && existingIndex >= 0)
		{
			_pinnedCommands.RemoveAt(existingIndex);
			ShowOperation("Unpinned", $"{commandName} removed from pinned commands.", InfoBarSeverity.Informational);
		}
		else
		{
			_pinnedCommands.Insert(0, commandName.Trim());
			while (_pinnedCommands.Count > MaxPinnedCommands)
			{
				_pinnedCommands.RemoveAt(_pinnedCommands.Count - 1);
			}

			ShowOperation("Pinned", $"{commandName} added to pinned commands.", InfoBarSeverity.Success);
		}

		PersistPinnedCommands();
		UpdatePinnedCommands();
		UpdateFavoriteCommandButtonState();
	}

	private int? TryFindCommandIndex(List<string> list, string commandName)
	{
		for (var i = 0; i < list.Count; i++)
		{
			if (string.Equals(list[i], commandName, StringComparison.OrdinalIgnoreCase))
			{
				return i;
			}
		}

		return null;
	}

	private bool IsPinnedCommand(string? commandName)
	{
		if (string.IsNullOrWhiteSpace(commandName))
		{
			return false;
		}

		var normalized = commandName.Trim();
		return _pinnedCommands.Any(c => string.Equals(c, normalized, StringComparison.OrdinalIgnoreCase));
	}

	private void PinnedCommandPill_Click(object sender, RoutedEventArgs e)
	{
		if (sender is not Button { Tag: string commandName })
		{
			return;
		}

		if (!TrySelectCommand(commandName))
		{
			ShowOperation("Command Unavailable", $"Pinned command \"{commandName}\" is no longer available.", InfoBarSeverity.Warning);
		}
	}

	private void AddRecentCommand(string commandName)
	{
		if (string.IsNullOrWhiteSpace(commandName))
		{
			return;
		}

		var normalized = commandName.Trim();
		_recentCommands.RemoveAll(c => string.Equals(c, normalized, StringComparison.OrdinalIgnoreCase));
		_recentCommands.Insert(0, normalized);
		while (_recentCommands.Count > MaxRecentCommands)
		{
			_recentCommands.RemoveAt(_recentCommands.Count - 1);
		}

		UpdateRecentCommands();
	}

	private bool TrySelectCommand(string commandName)
	{
		if (string.IsNullOrWhiteSpace(commandName))
		{
			return false;
		}

		var selected = _allCommands.FirstOrDefault(c =>
			string.Equals(c.Name, commandName, StringComparison.OrdinalIgnoreCase));
		if (selected is null)
		{
			return false;
		}

		ClearFilters();
		CommandList.SelectedItem = selected;
		CommandList.ScrollIntoView(selected);
		return true;
	}

	private void RecentCommandPill_Click(object sender, RoutedEventArgs e)
	{
		if (sender is not Button { Tag: string commandName })
		{
			return;
		}

		if (!TrySelectCommand(commandName))
		{
			ShowOperation("Command Unavailable", $"Recent command \"{commandName}\" is no longer available.", InfoBarSeverity.Warning);
		}
	}

	private void SearchBox_TextChanged(object sender, TextChangedEventArgs e)
	{
		ApplyFilter();
	}

	private void CategoryCombo_SelectionChanged(object sender, SelectionChangedEventArgs e)
	{
		if (_isCategorySelectionSync)
		{
			return;
		}

		if (CategoryCombo.SelectedItem is string selectedCategory)
		{
			SetSelectedCategory(selectedCategory);
		}
	}

	private void CategoryPill_Click(object sender, RoutedEventArgs e)
	{
		if (sender is not Button { Tag: string category })
		{
			return;
		}

		SetSelectedCategory(category);
	}

	private void SetSelectedCategory(string category)
	{
		_selectedCategoryFilter = string.IsNullOrWhiteSpace(category)
			? AllCategoriesFilter
			: category;

		_isCategorySelectionSync = true;
		var desired = _selectedCategoryFilter;
		CategoryCombo.SelectedItem = desired;
		ApplyCategorySelectionState();
		_isCategorySelectionSync = false;
		ApplyFilter();
	}

	private void ApplyCategorySelectionState()
	{
		var normalStyle = (Style)Application.Current.Resources["CategoryPillButtonStyle"];
		var selectedStyle = (Style)Application.Current.Resources["CategoryPillButtonSelectedStyle"];

		foreach (var pair in _categoryPills)
		{
			pair.Value.Style = string.Equals(pair.Key, _selectedCategoryFilter, StringComparison.OrdinalIgnoreCase)
				? selectedStyle
				: normalStyle;
		}
	}

	private void ClockTimer_Tick(object? sender, object e)
	{
		UpdateClockText();
	}

	private void UpdateClockText()
	{
		ClockText.Text = DateTime.Now.ToString("HH:mm:ss", CultureInfo.CurrentCulture);
	}

	private void UpdateProfileState(string state)
	{
		ProfileMetaText.Text = string.IsNullOrWhiteSpace(_systemProfileMeta)
			? state
			: $"{state} · {_systemProfileMeta}";
		ProfileStateText.Text = state;
	}

	private static string GetUserProfileLabel()
	{
		var user = Environment.UserName;
		if (string.IsNullOrWhiteSpace(user))
		{
			return "Local user";
		}

		return string.IsNullOrWhiteSpace(Environment.UserDomainName)
			? user
			: $"{Environment.UserDomainName}\\{user}";
	}

	private static string GetUserProfileMetaLabel()
	{
		var machine = Environment.MachineName;
		var timezone = TimeZoneInfo.Local.DisplayName;
		var runtimeBitness = Environment.Is64BitOperatingSystem ? "64-bit" : "32-bit";
		return $"{machine} · {timezone} · {runtimeBitness}";
	}

	private void LoadPinnedCommands()
	{
		_pinnedCommands.Clear();
		try
		{
			string? raw = null;
			if (File.Exists(PinnedCommandsPath)) raw = File.ReadAllText(PinnedCommandsPath);
			else
			{
				// Retain packaged preferences on first launch; unpackaged builds do not require package identity.
				try { raw = ApplicationData.Current.LocalSettings.Values[PinnedCommandsStorageKey] as string; }
				catch (Exception) { /* Package-backed settings are unavailable in portable builds. */ }
			}
			if (!string.IsNullOrWhiteSpace(raw))
			{
				var commands = raw.Split('\n');
				foreach (var item in commands)
				{
					var commandName = item.Trim();
					if (string.IsNullOrWhiteSpace(commandName))
					{
						continue;
					}

					if (_pinnedCommands.Any(c => string.Equals(c, commandName, StringComparison.OrdinalIgnoreCase)))
					{
						continue;
					}

					_pinnedCommands.Add(commandName);
				}
			}
		}
		catch (IOException) { ShowOperation("Pinned Commands", "Saved pins could not be loaded. You can still browse and run commands.", InfoBarSeverity.Warning); }
		catch (UnauthorizedAccessException) { ShowOperation("Pinned Commands", "Saved pins are unavailable for this user.", InfoBarSeverity.Warning); }

		while (_pinnedCommands.Count > MaxPinnedCommands)
		{
			_pinnedCommands.RemoveAt(_pinnedCommands.Count - 1);
		}

		UpdatePinnedCommands();
	}

	private void PersistPinnedCommands()
	{
		try
		{
			Directory.CreateDirectory(Path.GetDirectoryName(PinnedCommandsPath)!);
			var temporary = PinnedCommandsPath + ".tmp";
			File.WriteAllText(temporary, string.Join('\n', _pinnedCommands));
			File.Move(temporary, PinnedCommandsPath, overwrite: true);
		}
		catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
		{
			ShowOperation("Pinned Commands", "Pins are available for this session, but could not be saved.", InfoBarSeverity.Warning);
		}
	}

	private static string PinnedCommandsPath => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
		"SuperpowerShell", "ui", "pinned-commands.txt");

	private void UpdateFilterClearVisibility()
	{
		var categoryActive = !string.Equals(_selectedCategoryFilter, AllCategoriesFilter, StringComparison.OrdinalIgnoreCase);
		var queryActive = !string.IsNullOrWhiteSpace(SearchBox.Text);
		var hasActiveFilter = categoryActive || queryActive;
		ClearFiltersButton.Visibility = hasActiveFilter ? Visibility.Visible : Visibility.Collapsed;
	}

	private void UpdateFavoriteCommandButtonState()
	{
		if (FavoriteCommandText is null || FavoriteCommandButton is null)
		{
			return;
		}

		var isCommandSelected = _selectedCommand is not null;
		FavoriteCommandButton.IsEnabled = isCommandSelected;
		var isPinned = isCommandSelected && IsPinnedCommand(_selectedCommand!.Name);
		FavoriteCommandText.Text = isPinned ? "Pinned" : "Pin";
	}

	private void RootGrid_KeyDown(object sender, KeyRoutedEventArgs e)
	{
		if (_isBusy) return;
		if (IsControlKeyDown() && e.Key == VirtualKey.F)
		{
			SearchBox.Focus(FocusState.Keyboard);
			e.Handled = true;
			return;
		}

		if (IsControlKeyDown() && e.Key == VirtualKey.R)
		{
			if (RunButton.IsEnabled)
			{
				RunButton_Click(this, new RoutedEventArgs());
			}
			else
			{
				ShowOperation("Run", "Run is not available for current selection.", InfoBarSeverity.Warning);
			}

			e.Handled = true;
			return;
		}

		if (e.Key == VirtualKey.F5)
		{
			_ = RefreshCatalogAsync();
			e.Handled = true;
			return;
		}

		if (e.Key == VirtualKey.Escape)
		{
			if (!string.IsNullOrWhiteSpace(SearchBox.Text) ||
				!string.Equals(_selectedCategoryFilter, AllCategoriesFilter, StringComparison.OrdinalIgnoreCase))
			{
				ClearFilters();
				e.Handled = true;
			}
		}

		if (IsControlKeyDown() && e.Key == VirtualKey.P)
		{
			FavoriteCommandButton_Click(this, new RoutedEventArgs());
			e.Handled = true;
			return;
		}
	}

	private static bool IsControlKeyDown()
	{
		return InputKeyboardSource.GetKeyStateForCurrentThread(VirtualKey.Control)
			.HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down);
	}

	private void ClearFiltersButton_Click(object sender, RoutedEventArgs e)
	{
		ClearFilters();
	}

	private void SortCombo_SelectionChanged(object sender, SelectionChangedEventArgs e)
	{
		if (SortCombo.SelectedItem is not ComboBoxItem selectedSort ||
			selectedSort.Tag is not string mode)
		{
			return;
		}

		_sortMode = string.Equals(mode, "Category", StringComparison.OrdinalIgnoreCase)
			? CommandSortMode.Category
			: CommandSortMode.Name;
		ApplyFilter();
	}

	private void ClearFilters()
	{
		SearchBox.Text = string.Empty;
		SetSelectedCategory(AllCategoriesFilter);
		UpdateFilterClearVisibility();
		SearchBox.Focus(FocusState.Programmatic);
	}

	private void ClearPinnedButton_Click(object sender, RoutedEventArgs e)
	{
		_pinnedCommands.Clear();
		PersistPinnedCommands();
		UpdatePinnedCommands();
		UpdateFavoriteCommandButtonState();
	}

	private void MainWindow_Closed(object sender, WindowEventArgs args)
	{
		_clockTimer.Stop();
		_runCancellationTokenSource?.Cancel();
	}

	private void CommandList_SelectionChanged(object sender, SelectionChangedEventArgs e)
	{
		if (_buildingParameterForm) return;
		var selected = CommandList.SelectedItem as SpsCommand;
		if (selected is null)
		{
			_selectedCommand = null;
			CommandNameText.Text = "Select a Command…";
			CommandSynopsisText.Text = string.Empty;
			CommandPathText.Text = string.Empty;
			ParametersPanel.Children.Clear();
			_parameterInputs.Clear();
			_commandPreview = string.Empty;
			CommandPreviewText.Text = "Select a command to configure it.";
			CopyPreviewButton.IsEnabled = false;
			UpdateRunButtonState();
			UpdateFavoriteCommandButtonState();
			return;
		}

		if (e != null && !_selectingCatalogDefault && !ReferenceEquals(selected, _selectedCommand))
			_usage.Record("selected", selected.RelativePath);
		_selectedCommand = selected;
		CommandNameText.Text = selected.DisplayTitle;
		CommandSynopsisText.Text = selected.Synopsis;
		CommandPathText.Text = selected.RelativePath;

		_buildingParameterForm = true;
		_setSelector = null;
		ParametersPanel.Children.Clear();
		_parameterInputs.Clear();
		RawArgsTextBox.Text = string.Empty;
		WhatIfCheckBox.IsChecked = false;
		WhatIfCheckBox.Visibility = selected.SupportsShouldProcess ? Visibility.Visible : Visibility.Collapsed;
		if (selected.Parameters.Count == 0)
		{
			ParametersPanel.Children.Add(new TextBlock
			{
				Text = "This command has no declared parameters. Add advanced arguments only when the command documentation calls for them.",
				TextWrapping = TextWrapping.Wrap,
				Foreground = (Microsoft.UI.Xaml.Media.Brush)Application.Current.Resources["TextFillColorSecondaryBrush"]
			});
		}
		else
		{
			var descriptors = selected.Parameters.Distinct(StringComparer.OrdinalIgnoreCase)
				.Select(name => selected.ParameterDetails.FirstOrDefault(p => p.Name.Equals(name, StringComparison.OrdinalIgnoreCase))
					?? new SpsParameter { Name = name, TypeName = "string" })
				.OrderByDescending(p => p.IsMandatory).ThenBy(p => p.Name);
			var setNames = selected.ParameterDetails.SelectMany(p => p.ParameterSets).Distinct(StringComparer.OrdinalIgnoreCase).OrderBy(n => n).ToArray();
			if (setNames.Length > 0)
			{
				_setSelector = new ComboBox { Header = "Parameter Set", HorizontalAlignment = HorizontalAlignment.Stretch };
				_setSelector.Items.Add(new ComboBoxItem { Content = "Automatic" });
				foreach (var set in setNames) _setSelector.Items.Add(new ComboBoxItem { Content = set, Tag = set });
				_setSelector.SelectedIndex = 0;
				_setSelector.SelectionChanged += (_, _) =>
				{
					foreach (var field in selected.ParameterDetails)
						if (_parameterInputs.TryGetValue(field.Name, out var input) && input.Parent is FrameworkElement section)
							section.Visibility = FieldInSelectedSet(field) ? Visibility.Visible : Visibility.Collapsed;
					ValidateInputs();
				};
				ParametersPanel.Children.Add(_setSelector);
			}
			foreach (var parameter in descriptors)
			{
				AddParameterInput(parameter);
			}
		}

		_buildingParameterForm = false;
		ValidateInputs();
		WorkbenchTabs.SelectedItem = ConfigureTab;
		UpdateFavoriteCommandButtonState();
	}

	// Seed a suffix only on the first edit. Keep the insertion point in the filename
	// and release the suggested suffix when the operator supplies their own dot.
	private static void EnableExtensionCompletion(TextBox input, string extension)
	{
		string previous = string.Empty;
		bool suggested = false;
		bool updating = false;
		input.TextChanging += (_, _) =>
		{
			if (updating) return;
			string value = input.Text;
			string? replacement = null;
			int caret = 0;
			if (input.FocusState != FocusState.Unfocused)
			{
				if (previous.Length == 0 && value.Length > 0)
				{
					string leaf = Path.GetFileName(value);
					if (leaf.Length > 0 && !leaf.Contains('.') && !string.IsNullOrWhiteSpace(leaf))
					{
						replacement = value + extension;
						caret = value.Length;
						suggested = true;
					}
				}
				else if (suggested && value == extension)
				{
					replacement = string.Empty;
					suggested = false;
				}
				else if (suggested && value.EndsWith("." + extension, StringComparison.Ordinal))
				{
					replacement = value[..^extension.Length];
					caret = replacement.Length;
					suggested = false;
				}
			}
			if (replacement != null)
			{
				updating = true;
				try { input.Text = replacement; input.Select(caret, 0); }
				finally { updating = false; }
			}
			else if (!value.EndsWith(extension, StringComparison.Ordinal)) suggested = false;
			previous = input.Text;
		};
	}

	/// <summary>Builds native controls from static metadata without filling in or evaluating defaults.</summary>
	private void AddParameterInput(SpsParameter parameter)
	{
		var section = new StackPanel { Spacing = 4 };
		var label = $"-{parameter.Name} · {parameter.TypeName}{(parameter.IsMandatory ? " · required" : string.Empty)}";
		if (parameter.ParameterSets.Count > 0) label += " · " + string.Join(", ", parameter.ParameterSets);
		if (parameter.RequiredInSets.Count > 0) label += " · required in " + string.Join(", ", parameter.RequiredInSets);
		Control input;
		if (parameter.IsSwitch || parameter.TypeName.Equals("bool", StringComparison.OrdinalIgnoreCase)
			|| parameter.TypeName.Equals("System.Boolean", StringComparison.OrdinalIgnoreCase) || (parameter.ValidateSet.Count > 0 && !parameter.IsArray))
		{
			var choices = new ComboBox { Header = label, HorizontalAlignment = HorizontalAlignment.Stretch };
			choices.Items.Add(new ComboBoxItem { Content = "Use Command Default", Tag = null });
			var values = parameter.IsSwitch || parameter.TypeName.Equals("bool", StringComparison.OrdinalIgnoreCase)
				|| parameter.TypeName.Equals("System.Boolean", StringComparison.OrdinalIgnoreCase)
				? new[] { "true", "false" } : parameter.ValidateSet.ToArray();
			foreach (var value in values) choices.Items.Add(new ComboBoxItem { Content = value, Tag = value });
			choices.SelectedIndex = 0;
			choices.SelectionChanged += (_, _) => ValidateInputs();
			input = choices;
		}
		else
		{
			var text = new TextBox
			{
				Header = label,
				AcceptsReturn = parameter.IsArray,
				PlaceholderText = parameter.IsArray ? "One literal value per line" : parameter.PathKind.Length > 0 ? $"Enter {parameter.PathKind.ToLowerInvariant()} path" : parameter.IsMandatory ? "Enter a required value" : "Leave empty to use command default",
				Style = (Style)Application.Current.Resources["ParameterInputStyle"]
			};
			if (!parameter.IsArray && parameter.PathKind == "File" && !string.IsNullOrEmpty(parameter.FileExtension))
			{
				text.PlaceholderText = $"Enter a {parameter.FileExtension} file path";
				EnableExtensionCompletion(text, parameter.FileExtension);
			}
			text.TextChanged += (_, _) => ValidateInputs();
			input = text;
		}
		AutomationProperties.SetName(input, $"{parameter.Name} parameter value");
		AutomationProperties.SetHelpText(input, parameter.Description);
		_parameterInputs[parameter.Name] = input;
		if (input is TextBox pathInput && !parameter.IsArray && parameter.PathKind.Length > 0)
		{
			var choosePath = new Button { Content = $"Choose {SpsCommand.FormatWords(parameter.PathKind)}…" };
			AutomationProperties.SetName(choosePath, $"Choose path for {parameter.Name}");
			choosePath.Click += async (_, _) =>
			{
				if (_isBusy) return;
				try
				{
					var handle = WinRT.Interop.WindowNative.GetWindowHandle(this);
					if (parameter.PathKind == "Directory")
					{
						var picker = new Windows.Storage.Pickers.FolderPicker();
						picker.FileTypeFilter.Add("*"); WinRT.Interop.InitializeWithWindow.Initialize(picker, handle);
						if (await picker.PickSingleFolderAsync() is { } folder) pathInput.Text = folder.Path;
					}
					else
					{
						var picker = new Windows.Storage.Pickers.FileOpenPicker();
						picker.FileTypeFilter.Add("*"); WinRT.Interop.InitializeWithWindow.Initialize(picker, handle);
						if (await picker.PickSingleFileAsync() is { } file) pathInput.Text = file.Path;
					}
				}
				catch (Exception ex) { ShowOperation("Path Unavailable", ex.Message, InfoBarSeverity.Warning); }
			};
			var pathRow = new Grid { ColumnSpacing = 6 };
			pathRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
			pathRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
			choosePath.VerticalAlignment = VerticalAlignment.Bottom;
			Grid.SetColumn(choosePath, 1);
			pathRow.Children.Add(pathInput);
			pathRow.Children.Add(choosePath);
			section.Children.Add(pathRow);
		}
		else
		{
			section.Children.Add(input);
		}
		if (!string.IsNullOrWhiteSpace(parameter.Description))
		{
			section.Children.Add(new TextBlock { Text = parameter.Description, TextWrapping = TextWrapping.Wrap,
				Style = (Style)Application.Current.Resources["CaptionTextStyle"] });
		}
		if (!string.IsNullOrWhiteSpace(parameter.DefaultValue))
		{
			section.Children.Add(new TextBlock { Text = $"Default expression: {parameter.DefaultValue}", TextWrapping = TextWrapping.Wrap,
				Style = (Style)Application.Current.Resources["CaptionTextStyle"] });
		}
		ParametersPanel.Children.Add(section);
	}

	/// <summary>Omission is distinct from a literal false value; text is forwarded without trimming.</summary>
	private bool FieldInSelectedSet(SpsParameter field) =>
		SelectedParameterSet is not string set || field.ParameterSets.Count == 0 || field.ParameterSets.Contains(set, StringComparer.OrdinalIgnoreCase);

	private Dictionary<string, string> ReadParameterValues()
	{
		var values = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
		foreach (var pair in _parameterInputs)
		{
			if (pair.Value.Parent is FrameworkElement { Visibility: Visibility.Collapsed }) continue;
			if (pair.Value is TextBox text && text.Text.Length > 0) values[pair.Key] = text.Text;
			else if (pair.Value is ComboBox choice && choice.SelectedItem is ComboBoxItem { Tag: string value }) values[pair.Key] = value;
		}
		if (_selectedCommand?.SupportsShouldProcess == true && WhatIfCheckBox.IsChecked == true) values["WhatIf"] = "true";
		return values;
	}

	private IReadOnlyList<string> ReadAdvancedArguments()
	{
		return CommandArgumentParser.Parse(RawArgsTextBox.Text);
	}

	private void FavoriteCommandButton_Click(object sender, RoutedEventArgs e)
	{
		if (_selectedCommand is null)
		{
			ShowOperation("Pin Command", "Select a command before pinning.", InfoBarSeverity.Warning);
			return;
		}

		TogglePinnedCommand(_selectedCommand.Name);
	}

	private void OpenCommandPathButton_Click(object sender, RoutedEventArgs e)
	{
		if (_selectedCommand is null || string.IsNullOrWhiteSpace(_selectedCommand.RelativePath))
		{
			ShowOperation("Open Path", "No selected command path available.", InfoBarSeverity.Warning);
			return;
		}

		string normalizedPath;
		try
		{
			normalizedPath = _bridge.GetCommandPath(_selectedCommand);
		}
		catch (Exception ex)
		{
			ShowOperation("Open Path", $"Unable to open path: {ex.Message}", InfoBarSeverity.Warning);
			return;
		}

		if (Directory.Exists(normalizedPath))
		{
			System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo
			{
				FileName = normalizedPath,
				UseShellExecute = true
			});

			ShowOperation("Open Path", $"Opened command path: {normalizedPath}", InfoBarSeverity.Informational);
			return;
		}

		if (File.Exists(normalizedPath))
		{
			var parentDirectory = Path.GetDirectoryName(normalizedPath);
			if (!string.IsNullOrWhiteSpace(parentDirectory) && Directory.Exists(parentDirectory))
			{
				var explorerArg = $"/select,\"{normalizedPath}\"";
				System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo
				{
					FileName = "explorer.exe",
					Arguments = explorerArg,
					UseShellExecute = true
				});
				ShowOperation("Open Path", $"Opened command file: {normalizedPath}", InfoBarSeverity.Informational);
				return;
			}
		}

		ShowOperation("Open Path", $"Command path is unavailable: {normalizedPath}", InfoBarSeverity.Warning);
	}

	private void CommandList_DoubleTapped(object sender, Microsoft.UI.Xaml.Input.DoubleTappedRoutedEventArgs e)
	{
		if (_selectedCommand is not null)
		{
			WorkbenchTabs.SelectedItem = ConfigureTab;
			ShowOperation("Configure", "Review the parameters and command preview, then choose Run or press Ctrl+R.");
		}
	}

	private async void RunButton_Click(object sender, RoutedEventArgs e)
	{
		if (_selectedCommand is null || _isBusy)
		{
			return;
		}

		if (!ValidateInputs())
		{
			ShowOperation("Check Arguments", RawArgsValidationText.Text, InfoBarSeverity.Error);
			RawArgsTextBox.Focus(FocusState.Programmatic);
			return;
		}

		// Freeze identity and arguments before the first await so history always describes this run.
		var command = _selectedCommand;
		var parameterValues = ReadParameterValues();
		var rawArgs = ReadAdvancedArguments();
		var preview = _commandPreview;
		var rawText = RawArgsTextBox.Text;
		var useWhatIf = WhatIfCheckBox.IsChecked == true;
		var startedAt = DateTimeOffset.UtcNow;
		var timer = System.Diagnostics.Stopwatch.StartNew();
		var runId = Guid.NewGuid().ToString("N");
		var outcome = "failed";
		_usage.Record("started", command.RelativePath, runId);
		_runCancellationTokenSource?.Dispose();
		_runCancellationTokenSource = new CancellationTokenSource();
		var cancellationToken = _runCancellationTokenSource.Token;
		_displayedRun = null;
		SetBusyState(true, $"Running {command.DisplayTitle}...");
		InvocationText.Text = preview;
		OutputTextBox.Text = "Running...";
		ErrorTextBox.Text = string.Empty;
		ExitCodeText.Text = "Exit code: running";
		WorkbenchTabs.SelectedItem = ResultsTab;

		try
		{
			var live = new RunOutput();
			var outputTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(250) };
			outputTimer.Tick += (_, _) => { OutputTextBox.Text = live.Output; ErrorTextBox.Text = live.Error; };
			outputTimer.Start();
			SpsRunResult runResult;
			try
			{
				runResult = await _bridge.RunToolAsync(command, parameterValues, rawArgs, cancellationToken, live);
				outcome = runResult.Cancelled ? "cancelled" : runResult.Success ? "success" : "failed";
			}
			catch (OperationCanceledException)
			{
				outcome = "cancelled";
				throw;
			}
			finally
			{
				timer.Stop();
				outputTimer.Stop();
				_usage.Record("finished", command.RelativePath, runId, outcome, timer.ElapsedMilliseconds);
			}
			_monitoring.AddBreadcrumb(
				"sps.command",
				"SPS command completed.",
				runResult.ExitCode == 0 ? MonitoringLevel.Information : MonitoringLevel.Warning,
				new Dictionary<string, string?>
				{
					["command"] = command.Name,
					["exit_code"] = runResult.ExitCode.ToString()
				});
			var displayOutput = runResult.Output;
			if (command.Name == "compare-investigations" && runResult.Success && parameterValues.TryGetValue("OutputJson", out var comparisonPath))
				displayOutput = FormatComparison(comparisonPath);
			InvocationText.Text = preview;
			OutputTextBox.Text = string.IsNullOrWhiteSpace(displayOutput) ? "(no output)" : displayOutput;
			ErrorTextBox.Text = runResult.Error;
			ExitCodeText.Text = $"Exit code: {runResult.ExitCode}";
			_displayedRun = new SpsRunHistoryItem
			{
				Timestamp = startedAt,
				Invocation = preview,
				Command = command.Name,
				ParameterValues = parameterValues,
				RawArguments = rawText,
				UseWhatIf = useWhatIf,
				DurationSeconds = timer.Elapsed.TotalSeconds,
				Output = string.IsNullOrWhiteSpace(displayOutput) ? "(no output)" : displayOutput,
				Error = runResult.Error,
				Cancelled = runResult.Cancelled,
				ExitCode = runResult.ExitCode
			};
			AddHistory(_displayedRun);
			AddRecentCommand(command.Name);
			if (command.Name == "run-windows-quick-triage" && parameterValues.TryGetValue("Profile", out var profile) && profile == "InvestigateThisPC"
				&& parameterValues.TryGetValue("OutputDirectory", out var directory))
			{
				var manifest = Path.Combine(directory, "investigation.json");
				if (runResult.Cancelled && directory == _guidedDirectory && !File.Exists(manifest))
				{
					Directory.CreateDirectory(directory);
					using var early = new FileStream(manifest, FileMode.CreateNew, FileAccess.Write);
					System.Text.Json.JsonSerializer.Serialize(early, new { Profile = "InvestigateThisPC", SchemaVersion = "1.0", RunId = Guid.NewGuid(), Status = "Cancelled", StartedAt = startedAt, EndedAt = DateTimeOffset.UtcNow, Steps = Array.Empty<object>() });
				}
				if (File.Exists(manifest))
				{
					var report = InvestigationReport.Open(manifest);
					if (runResult.Cancelled && directory == _guidedDirectory && report.Status == "Incomplete")
						await File.WriteAllTextAsync(Path.Combine(directory, report.RunId + ".cancelled"), "");
					_guidedDirectory = null;
					await InspectInvestigationAsync(manifest);
				}
			}

			var suffix = runResult.Cancelled ? "Cancelled. Partial output retained." : runResult.ExitCode == 0 ? "Completed successfully." : "Completed with errors.";
			ShowOperation("Run Finished", suffix, runResult.ExitCode == 0 ? InfoBarSeverity.Success : InfoBarSeverity.Warning);
		}
		catch (OperationCanceledException)
		{
			_monitoring.AddBreadcrumb(
				"sps.command",
				"SPS command cancelled by the operator.",
				MonitoringLevel.Warning,
				new Dictionary<string, string?> { ["command"] = command.Name });
			OutputTextBox.Text = "(cancelled)";
			ExitCodeText.Text = "Exit code: cancelled";
			_displayedRun = null;
			ShowOperation("Cancelled", "Run was cancelled by user.", InfoBarSeverity.Warning);
		}
		catch (Exception ex)
		{
			_monitoring.CaptureException(
				ex,
				"command.run",
				properties: new Dictionary<string, string?> { ["command"] = command.Name });
			ErrorTextBox.Text = ex.ToString();
			ExitCodeText.Text = "Exit code: failed to launch";
			_displayedRun = null;
			ShowOperation("Run Failed", ex.Message, InfoBarSeverity.Error);
		}
		finally
		{
			_runCancellationTokenSource?.Dispose();
			_runCancellationTokenSource = null;
			SetBusyState(false);
		}
	}

	private async void RefreshButton_Click(object sender, RoutedEventArgs e)
	{
		await RefreshCatalogAsync();
	}

	private void RawArgsTextBox_TextChanged(object sender, TextChangedEventArgs e)
	{
		ValidateInputs();
	}

	private bool ValidateInputs()
	{
		if (_buildingParameterForm || RawArgsTextBox is null || CommandPreviewText is null
			|| CopyPreviewButton is null || RawArgsValidationText is null) return false;
		try
		{
			var arguments = ReadAdvancedArguments();
			if (SelectedParameterSet is string set && _selectedCommand is not null && arguments.Count == 0)
			{
				var values = ReadParameterValues();
				var missing = _selectedCommand.ParameterDetails.Where(p => p.RequiredInSets.Contains(set, StringComparer.OrdinalIgnoreCase) && !values.ContainsKey(p.Name));
				foreach (var field in missing) throw new InvalidOperationException($"Provide -{field.Name} for the {set} parameter set.");
			}
			_commandPreview = _selectedCommand is null ? string.Empty
				: CommandInvocationBuilder.FormatPowerShell(CommandInvocationBuilder.Build(_selectedCommand, ReadParameterValues(), arguments));
			CommandPreviewText.Text = _commandPreview.Length == 0 ? "Select a command to configure it." : _commandPreview;
			_inputsAreValid = true;
			RawArgsValidationText.Text = string.Empty;
			RawArgsValidationText.Visibility = Visibility.Collapsed;
		}
		catch (InvalidOperationException ex)
		{
			_inputsAreValid = false;
			RawArgsValidationText.Text = $"Arguments are not valid: {ex.Message}";
			RawArgsValidationText.Visibility = Visibility.Visible;
			_commandPreview = string.Empty;
			CommandPreviewText.Text = "Complete the required fields and correct the arguments to preview this command.";
		}

		CopyPreviewButton.IsEnabled = _inputsAreValid && _selectedCommand is not null;
		UpdateRunButtonState();
		return _inputsAreValid;
	}

	private void UpdateRunButtonState()
	{
		RunButton.IsEnabled = !_isBusy && _inputsAreValid && _selectedCommand is not null;
	}

	private void AddHistory(SpsRunHistoryItem entry)
	{
		_history.Insert(0, entry);
		while (_history.Count > MaxHistoryItems)
		{
			_history.RemoveAt(_history.Count - 1);
		}

		HistoryList.ItemsSource = null;
		HistoryList.ItemsSource = _history;
		// A newly completed run owns the result surface, even if an older history entry was selected.
		HistoryList.SelectedItem = entry;
	}

	private void SetBusyState(bool isBusy, string? statusMessage = null)
	{
		_isBusy = isBusy;
		BusyRing.IsActive = isBusy;
		UpdateRunButtonState();
		RefreshButton.IsEnabled = !isBusy;
		InvestigateButton.IsEnabled = !isBusy;
		OpenInvestigationButton.IsEnabled = !isBusy;
		CompareInvestigationsButton.IsEnabled = !isBusy;
		CancelButton.IsEnabled = isBusy && _runCancellationTokenSource is not null;
		CancelRunButton.IsEnabled = CancelButton.IsEnabled;
		CommandList.IsEnabled = !isBusy;
		SearchBox.IsEnabled = !isBusy;
		CategoryCombo.IsEnabled = !isBusy;
		ClearFiltersButton.IsEnabled = !isBusy;
		QuickAccessExpander.IsEnabled = !isBusy;
		if (_setSelector != null) _setSelector.IsEnabled = !isBusy;
		foreach (var control in _parameterInputs.Values) control.IsEnabled = !isBusy;
		RawArgsTextBox.IsEnabled = !isBusy;
		WhatIfCheckBox.IsEnabled = !isBusy;
		HistoryList.IsEnabled = !isBusy;
		RestoreHistoryButton.IsEnabled = !isBusy && HistoryList.SelectedItem is SpsRunHistoryItem;
		SaveResultsButton.IsEnabled = !isBusy && _displayedRun is not null;
		ClearOutputButton.IsEnabled = !isBusy;
		UpdateProfileState(isBusy ? "Working" : "Ready");

		if (!string.IsNullOrWhiteSpace(statusMessage))
		{
			StatusText.Text = statusMessage;
		}
	}

	private void ShowOperation(string title, string message, InfoBarSeverity severity = InfoBarSeverity.Informational)
	{
		OperationInfoBar.IsOpen = true;
		OperationInfoBar.Title = title;
		OperationInfoBar.Message = message;
		OperationInfoBar.Severity = severity;
	}

	private void OpenLogFolderButton_Click(object sender, RoutedEventArgs e)
	{
		try
		{
			var logDirectory = Path.GetDirectoryName(_bridge.DebugLogPath);
			if (string.IsNullOrWhiteSpace(logDirectory))
			{
				throw new InvalidOperationException("Debug log directory is unavailable.");
			}

			if (!Directory.Exists(logDirectory))
			{
				Directory.CreateDirectory(logDirectory);
			}

			System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo
			{
				FileName = "explorer.exe",
				Arguments = $"\"{logDirectory}\"",
				UseShellExecute = true
			});

			ShowOperation("Log Folder", $"Opened debug folder: {logDirectory}", InfoBarSeverity.Informational);
		}
		catch (Exception ex)
		{
			_monitoring.CaptureException(ex, "log-folder.open", MonitoringLevel.Warning);
			ShowOperation("Log Folder", ex.Message, InfoBarSeverity.Error);
		}
	}

	private void CopyInvocationButton_Click(object sender, RoutedEventArgs e)
	{
		var invocation = _displayedRun?.Invocation;
		if (string.IsNullOrWhiteSpace(invocation))
		{
			ShowOperation("Copy", "No invocation text available.", InfoBarSeverity.Warning);
			return;
		}

		var data = new DataPackage();
		data.SetText(invocation);
		Clipboard.SetContent(data);
		Clipboard.Flush();
		ShowOperation("Copy", "Invocation copied to clipboard.", InfoBarSeverity.Success);
	}

	private void CopyOutputButton_Click(object sender, RoutedEventArgs e)
	{
		var output = OutputTextBox.Text;
		if (string.IsNullOrWhiteSpace(output))
		{
			ShowOperation("Copy", "There is no command output to copy.", InfoBarSeverity.Warning);
			return;
		}

		var data = new DataPackage();
		data.SetText(output);
		Clipboard.SetContent(data);
		Clipboard.Flush();
		ShowOperation("Copy", "Command output copied to clipboard.", InfoBarSeverity.Success);
	}

	private void CancelButton_Click(object sender, RoutedEventArgs e)
	{
		if (_runCancellationTokenSource is null || _runCancellationTokenSource.IsCancellationRequested)
		{
			ShowOperation("Cancel", "No active run to cancel.", InfoBarSeverity.Informational);
			return;
		}

		_runCancellationTokenSource.Cancel();
		CancelButton.IsEnabled = false;
		CancelRunButton.IsEnabled = false;
		ShowOperation("Cancel", "Run cancellation requested.", InfoBarSeverity.Warning);
	}

	private void ClearOutputButton_Click(object sender, RoutedEventArgs e)
	{
		_displayedRun = null;
		SaveResultsButton.IsEnabled = false;
		OutputTextBox.Text = string.Empty;
		ErrorTextBox.Text = string.Empty;
		ExitCodeText.Text = "Exit code: not run";
		InvocationText.Text = "No command has been run.";
		ShowOperation("Cleared", "Output and error output cleared.", InfoBarSeverity.Informational);
	}

	private async void RefreshLogButton_Click(object sender, RoutedEventArgs e)
	{
		await RefreshLogTailAsync();
	}

	private void HistoryList_SelectionChanged(object sender, SelectionChangedEventArgs e)
	{
		if (HistoryList.SelectedItem is not SpsRunHistoryItem selectedHistory)
		{
			return;
		}

		OutputTextBox.Text = selectedHistory.Output;
		_displayedRun = selectedHistory;
		RestoreHistoryButton.IsEnabled = !_isBusy;
		SaveResultsButton.IsEnabled = !_isBusy;
		ErrorTextBox.Text = selectedHistory.Error;
		ExitCodeText.Text = $"Exit code: {selectedHistory.ExitCode}";
		InvocationText.Text = selectedHistory.Invocation;
		WorkbenchTabs.SelectedItem = ResultsTab;
	}

	private void WhatIfCheckBox_Changed(object sender, RoutedEventArgs e) => ValidateInputs();

	private void CopyPreviewButton_Click(object sender, RoutedEventArgs e)
	{
		if (!ValidateInputs() || string.IsNullOrEmpty(_commandPreview)) return;
		var data = new DataPackage();
		data.SetText(_commandPreview);
		Clipboard.SetContent(data);
		Clipboard.Flush();
		ShowOperation("Copied", "PowerShell command copied. Run it from a shell where sps is available.", InfoBarSeverity.Success);
	}

	/// <summary>Restores a completed run for review without dispatching it again.</summary>
	private void RestoreHistoryButton_Click(object sender, RoutedEventArgs e)
	{
		if (_isBusy || HistoryList.SelectedItem is not SpsRunHistoryItem entry) return;
		ClearFilters();
		var command = _allCommands.FirstOrDefault(c => c.Name.Equals(entry.Command, StringComparison.OrdinalIgnoreCase));
		if (command is null) { ShowOperation("Unavailable", "This command is no longer in the catalog.", InfoBarSeverity.Warning); return; }
		CommandList.SelectedItem = command;
		// Rebuild even when the history entry targets the already selected command.
		CommandList_SelectionChanged(CommandList, null!);
		_buildingParameterForm = true;
		foreach (var pair in entry.ParameterValues)
		{
			if (!_parameterInputs.TryGetValue(pair.Key, out var control)) continue;
			if (control is TextBox text) text.Text = pair.Value;
			else if (control is ComboBox choice) choice.SelectedItem = choice.Items.OfType<ComboBoxItem>()
				.FirstOrDefault(item => string.Equals(item.Tag as string, pair.Value, StringComparison.OrdinalIgnoreCase));
		}
		RawArgsTextBox.Text = entry.RawArguments;
		WhatIfCheckBox.IsChecked = command.SupportsShouldProcess && entry.UseWhatIf;
		_buildingParameterForm = false;
		ValidateInputs();
		WorkbenchTabs.SelectedItem = ConfigureTab;
		ShowOperation("Configuration Restored", "Review the current command preview before running again.");
	}

	/// <summary>Exports the displayed completed result only after an operator chooses a destination.</summary>
	private async void SaveResultsButton_Click(object sender, RoutedEventArgs e)
	{
		var result = _displayedRun;
		if (result is null || _isBusy) return;
		try
		{
			var picker = new Windows.Storage.Pickers.FileSavePicker { SuggestedFileName = $"{result.Command}-{result.Timestamp:yyyyMMdd-HHmmss}" };
			picker.FileTypeChoices.Add("JSON result", new List<string> { ".json" });
			WinRT.Interop.InitializeWithWindow.Initialize(picker, WinRT.Interop.WindowNative.GetWindowHandle(this));
			var file = await picker.PickSaveFileAsync();
			if (file is null) return;
			var json = System.Text.Json.JsonSerializer.Serialize(result, new System.Text.Json.JsonSerializerOptions { WriteIndented = true });
			await FileIO.WriteTextAsync(file, json);
			ShowOperation("Results Saved", $"Saved {result.Command} results to {file.Name}.", InfoBarSeverity.Success);
		}
		catch (Exception ex) { ShowOperation("Export Failed", ex.Message, InfoBarSeverity.Error); }
	}

	private async void UsageStatistics_Click(object sender, RoutedEventArgs args)
	{
		string summary;
		try { summary = await Task.Run(_usage.Summary); }
		catch (Exception ex) { summary = $"Unable to read usage statistics: {ex.Message}"; }
		var content = new TextBox { Text = summary, IsReadOnly = true, AcceptsReturn = true, MaxHeight = 400,
			TextWrapping = TextWrapping.Wrap, Header = "Usage Across Workbench Sessions" };
		ScrollViewer.SetVerticalScrollBarVisibility(content, ScrollBarVisibility.Auto);
		await new ContentDialog { XamlRoot = RootGrid.XamlRoot, Title = "Usage Statistics",
			Content = content, CloseButtonText = "Close" }.ShowAsync();
	}

	private async Task RefreshLogTailAsync(bool announce = true)
	{
		try
		{
			var lines = await _bridge.GetDebugTailAsync(200);
			DebugLogTailTextBox.Text = lines.Count == 0
				? "(no debug log entries yet)"
				: string.Join(Environment.NewLine, lines);
			if (announce) ShowOperation("Debug Log", "Loaded debug log tail.", InfoBarSeverity.Informational);
		}
		catch (Exception ex)
		{
			DebugLogTailTextBox.Text = "(failed to load debug log)";
			_monitoring.CaptureException(ex, "log-tail.refresh", MonitoringLevel.Warning);
			ShowOperation("Debug Log", ex.Message, InfoBarSeverity.Warning);
		}
	}

	private enum CommandSortMode
	{
		Name,
		Category
	}
}

public sealed class SpsRunHistoryItem
{
	public DateTimeOffset Timestamp { get; init; }

	public string Invocation { get; init; } = string.Empty;

	public string Command { get; init; } = string.Empty;

	public int ExitCode { get; init; }

	public Dictionary<string, string> ParameterValues { get; init; } = new();

	public string RawArguments { get; init; } = string.Empty;

	public bool UseWhatIf { get; init; }

	public double DurationSeconds { get; init; }

	public string Output { get; init; } = string.Empty;

	public string Error { get; init; } = string.Empty;

	public bool Cancelled { get; init; }

	public string TimestampDisplay => Timestamp.ToString("HH:mm:ss");

	public string Display => $"[{(Cancelled ? "Cancelled" : ExitCode.ToString())}] {SpsCommand.TitleFor(Command)} · {DurationSeconds:F1}s";
}
