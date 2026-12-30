# Update Account - Discipline change to Ysis administrator

## Description

This notification informs the Ysis administrator when the discipline of an employee changes. The discipline of an existing Ysis account cannot be changed, so a new account must be created. The email contains the old and new discipline and the actions that must be taken.

## Configuration

### Custom event

1. Make sure `Discipline` is added in the field mapping of the Ysis connector and that **Use In Notifications** is enabled for this field. This is the default in the [fieldMapping.json](../../fieldMapping.json)
2. Go to **Business > Custom Events** and click **Add**
3. Fill in the following fields:
   - **Name**: For example `Ysis - Discipline is updated`
   - **System**: Select the Ysis connector
   - **Action**: Select **Account Update**
4. Add a condition with **Mode** `Is Updated` and **Field** `Discipline`

### Notification

5. Go to **Notifications > Configurations** and click **Add**
6. Fill in the following fields:
   - **Name**: For example `Ysis - Discipline change`
   - **Event**: Select the custom event created above
   - **Target system**: Select the Ysis connector
   - **Notification system**: Leave as **Email** (default)
7. Go to the **Configuration** tab and fill in **From**, **To** (the Ysis administrator) and **Subject**, for example `Ysis - Discipline change {{person.displayName}}`

### Import template

8. Go to the **Message** tab
9. Click the **Import MJML** icon in the toolbar on the right
10. Open one of the template files from this folder and copy the full content:
    - [template_nl.mjml](template_nl.mjml) - Dutch version
    - [template_en.mjml](template_en.mjml) - English version
11. Paste the MJML code into the import screen
12. Replace `customer` in `https://customer.helloid.com` with the name of your HelloID portal. Otherwise the logo of your organization is not shown in the email
13. Click **Import** and then **Save**

## Remarks

- The email is sent every time the update action runs for the account, also when nothing else is changed. This stops when the discipline in Ysis matches the mapped discipline again, for example after the new account is created

For more information, see [Custom notification events](https://docs.helloid.com/en/provisioning/notifications--provisioning-/custom-notification-events--conditional-notifications-.html).
