using System.Windows;
using VirtualGamepad.Core;

namespace ControllerHost.App;

public partial class DriverConsentDialog : Window
{
    public bool UserConsented { get; private set; }

    public DriverConsentDialog(DriverInstallConsentRequest request)
    {
        InitializeComponent();
        TitleText.Text = request.DriverDisplayName;
        SummaryText.Text = request.Summary;
        DisclosureText.Text = request.SecurityAndSigningDisclosure;
    }

    private void OnConsentChanged(object sender, RoutedEventArgs e)
    {
        InstallButton.IsEnabled = ConsentCheckBox.IsChecked == true;
    }

    private void OnInstallClick(object sender, RoutedEventArgs e)
    {
        UserConsented = ConsentCheckBox.IsChecked == true;
        DialogResult = true;
    }

    private void OnCancelClick(object sender, RoutedEventArgs e)
    {
        UserConsented = false;
        DialogResult = false;
    }
}
