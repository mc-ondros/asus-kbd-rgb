// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * HID LampArray RGB keyboard backlight driver for ASUS Vivobook laptops
 * (ITE5570 I2C-HID controller, 0B05:5570 – e.g. Vivobook S 16 M5606WA).
 *
 * The keyboard controller exposes a standard HID "LampArray" collection
 * (Usage Page 0x59, Windows "Dynamic Lighting").  This driver keeps the
 * device working as a normal HID device and additionally registers a
 * multicolor LED class device:
 *
 *   /sys/class/leds/asus:rgb:kbd_backlight/
 *       brightness        0..255
 *       multi_intensity   "R G B" (0..255 each)
 *       multi_index       "red green blue"
 *       autonomous        1 = firmware controls lighting, 0 = host controls
 *       lamp_count        number of lamps reported by the device
 *
 * Writing brightness / multi_intensity switches the device to host mode
 * and paints every lamp with that colour.
 */

#include <linux/hid.h>
#include <linux/led-class-multicolor.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/slab.h>
#include <linux/unaligned.h>
#include <linux/workqueue.h>

#define USB_VENDOR_ID_ASUSTEK		0x0b05
#define I2C_DEVICE_ID_ASUS_ITE5570	0x5570

/* Standard LampArray report IDs used by this controller */
#define LA_RID_ATTRIBUTES	0x41	/* LampArrayAttributesReport  (feature, get) */
#define LA_RID_ATTR_REQUEST	0x42	/* LampAttributesRequestReport (feature, set) */
#define LA_RID_ATTR_RESPONSE	0x43	/* LampAttributesResponseReport(feature, get) */
#define LA_RID_MULTI_UPDATE	0x44	/* LampMultiUpdateReport      (feature, set) */
#define LA_RID_RANGE_UPDATE	0x45	/* LampRangeUpdateReport      (feature, set) */
#define LA_RID_CONTROL		0x46	/* LampArrayControlReport     (feature, set) */

#define LA_ATTRIBUTES_LEN	23
#define LA_ATTR_REQUEST_LEN	3
#define LA_ATTR_RESPONSE_LEN	29
#define LA_RANGE_UPDATE_LEN	10
#define LA_CONTROL_LEN		2

#define LA_UPDATE_COMPLETE	0x01

#define LA_BUF_LEN		64

struct asus_la {
	struct hid_device *hdev;
	struct led_classdev_mc mc;
	struct mc_subled subled[3];
	struct mutex lock;		/* protects buf and state below */
	struct delayed_work resume_work;
	u8 *buf;			/* DMA-safe transfer buffer */

	u16 lamp_count;
	u32 min_update_us;
	u8 level_count[4];		/* R, G, B, Intensity level counts */
	bool autonomous;
};

static int la_get_feature(struct asus_la *la, u8 rid, size_t len)
{
	int ret;

	memset(la->buf, 0, LA_BUF_LEN);
	la->buf[0] = rid;
	ret = hid_hw_raw_request(la->hdev, rid, la->buf, len,
				 HID_FEATURE_REPORT, HID_REQ_GET_REPORT);
	if (ret < 0)
		return ret;
	return ret < 2 ? -EIO : 0;
}

static int la_set_feature(struct asus_la *la, size_t len)
{
	int ret;

	ret = hid_hw_raw_request(la->hdev, la->buf[0], la->buf, len,
				 HID_FEATURE_REPORT, HID_REQ_SET_REPORT);
	return ret < 0 ? ret : 0;
}

static int la_set_autonomous(struct asus_la *la, bool on)
{
	memset(la->buf, 0, LA_BUF_LEN);
	la->buf[0] = LA_RID_CONTROL;
	la->buf[1] = on ? 1 : 0;
	return la_set_feature(la, LA_CONTROL_LEN);
}

/* Map 0..255 onto 0..(level_count - 1) */
static u8 la_scale(u8 val, u8 levels)
{
	if (!levels)			/* unknown: pass through */
		return val;
	if (levels == 1)
		return val ? 1 : 0;
	return DIV_ROUND_CLOSEST((u32)val * (levels - 1), 255);
}

static int la_fill_all(struct asus_la *la, u8 r, u8 g, u8 b)
{
	u8 i = (r | g | b) ? 0xff : 0;

	memset(la->buf, 0, LA_BUF_LEN);
	la->buf[0] = LA_RID_RANGE_UPDATE;
	la->buf[1] = LA_UPDATE_COMPLETE;
	la->buf[2] = 0;				/* LampIdStart */
	la->buf[3] = 0;
	put_unaligned_le16(la->lamp_count ? la->lamp_count - 1 : 0,
			   &la->buf[4]);		/* LampIdEnd */
	la->buf[6] = la_scale(r, la->level_count[0]);
	la->buf[7] = la_scale(g, la->level_count[1]);
	la->buf[8] = la_scale(b, la->level_count[2]);
	la->buf[9] = la_scale(i, la->level_count[3]);
	return la_set_feature(la, LA_RANGE_UPDATE_LEN);
}

/* Must be called with la->lock held */
static int la_apply_locked(struct asus_la *la)
{
	struct led_classdev *cdev = &la->mc.led_cdev;
	int ret;

	led_mc_calc_color_components(&la->mc, cdev->brightness);

	ret = la_set_autonomous(la, false);
	if (ret)
		return ret;
	la->autonomous = false;

	return la_fill_all(la, la->subled[0].brightness,
			   la->subled[1].brightness,
			   la->subled[2].brightness);
}

static int la_brightness_set(struct led_classdev *cdev,
			     enum led_brightness brightness)
{
	struct led_classdev_mc *mc = lcdev_to_mccdev(cdev);
	struct asus_la *la = container_of(mc, struct asus_la, mc);
	int ret;

	mutex_lock(&la->lock);
	cdev->brightness = brightness;
	ret = la_apply_locked(la);
	mutex_unlock(&la->lock);

	if (ret)
		hid_warn(la->hdev, "failed to set colour: %d\n", ret);
	return ret;
}

/* ---- sysfs ------------------------------------------------------------ */

static struct asus_la *dev_to_la(struct device *dev)
{
	struct led_classdev *cdev = dev_get_drvdata(dev);

	return container_of(lcdev_to_mccdev(cdev), struct asus_la, mc);
}

static ssize_t autonomous_show(struct device *dev,
			       struct device_attribute *attr, char *buf)
{
	return sysfs_emit(buf, "%d\n", dev_to_la(dev)->autonomous);
}

static ssize_t autonomous_store(struct device *dev,
				struct device_attribute *attr,
				const char *buf, size_t count)
{
	struct asus_la *la = dev_to_la(dev);
	bool on;
	int ret;

	ret = kstrtobool(buf, &on);
	if (ret)
		return ret;

	mutex_lock(&la->lock);
	if (on) {
		ret = la_set_autonomous(la, true);
		if (!ret)
			la->autonomous = true;
	} else {
		ret = la_apply_locked(la);
	}
	mutex_unlock(&la->lock);

	return ret ? ret : count;
}
static DEVICE_ATTR_RW(autonomous);

static ssize_t lamp_count_show(struct device *dev,
			       struct device_attribute *attr, char *buf)
{
	return sysfs_emit(buf, "%u\n", dev_to_la(dev)->lamp_count);
}
static DEVICE_ATTR_RO(lamp_count);

static ssize_t min_update_interval_us_show(struct device *dev,
					   struct device_attribute *attr,
					   char *buf)
{
	return sysfs_emit(buf, "%u\n", dev_to_la(dev)->min_update_us);
}
static DEVICE_ATTR_RO(min_update_interval_us);

static struct attribute *la_attrs[] = {
	&dev_attr_autonomous.attr,
	&dev_attr_lamp_count.attr,
	&dev_attr_min_update_interval_us.attr,
	NULL
};

/*
 * led_classdev_multicolor_register() overrides led_cdev.groups, so these are
 * added to the LED device after registration (still inside probe, i.e. before
 * the HID device's "bind" uevent that the udev rule listens for).
 */
static const struct attribute_group la_group = {
	.attrs = la_attrs,
};

/* ---- probing ---------------------------------------------------------- */

static bool la_has_report(struct hid_device *hdev, u8 rid)
{
	struct hid_report_enum *re = &hdev->report_enum[HID_FEATURE_REPORT];

	return re->report_id_hash[rid] != NULL;
}

static int la_query(struct asus_la *la)
{
	int ret;

	ret = la_get_feature(la, LA_RID_ATTRIBUTES, LA_ATTRIBUTES_LEN);
	if (ret)
		return ret;

	la->lamp_count = get_unaligned_le16(&la->buf[1]);
	la->min_update_us = get_unaligned_le32(&la->buf[19]);
	hid_info(la->hdev,
		 "LampArray: %u lamp(s), bbox %ux%ux%u um, kind %u, min update %u us\n",
		 la->lamp_count, get_unaligned_le32(&la->buf[3]),
		 get_unaligned_le32(&la->buf[7]),
		 get_unaligned_le32(&la->buf[11]),
		 get_unaligned_le32(&la->buf[15]), la->min_update_us);

	if (!la->lamp_count)
		return -ENODEV;

	/* Read the colour capabilities of lamp 0 */
	memset(la->level_count, 0, sizeof(la->level_count));
	memset(la->buf, 0, LA_BUF_LEN);
	la->buf[0] = LA_RID_ATTR_REQUEST;
	put_unaligned_le16(0, &la->buf[1]);
	if (la_set_feature(la, LA_ATTR_REQUEST_LEN))
		return 0;
	if (la_get_feature(la, LA_RID_ATTR_RESPONSE, LA_ATTR_RESPONSE_LEN))
		return 0;

	memcpy(la->level_count, &la->buf[23], 4);
	hid_info(la->hdev,
		 "LampArray: lamp0 levels R%u G%u B%u I%u, programmable %u\n",
		 la->buf[23], la->buf[24], la->buf[25], la->buf[26],
		 la->buf[27]);

	/* Guard against nonsense values */
	return 0;
}

#ifdef CONFIG_PM
static void asus_la_resume_work(struct work_struct *work);
#endif

static int asus_la_probe(struct hid_device *hdev,
			 const struct hid_device_id *id)
{
	struct asus_la *la;
	int ret;

	ret = hid_parse(hdev);
	if (ret)
		return ret;

	ret = hid_hw_start(hdev, HID_CONNECT_DEFAULT);
	if (ret)
		return ret;

	if (!la_has_report(hdev, LA_RID_ATTRIBUTES) ||
	    !la_has_report(hdev, LA_RID_RANGE_UPDATE) ||
	    !la_has_report(hdev, LA_RID_CONTROL)) {
		hid_info(hdev, "no LampArray reports, acting as plain HID\n");
		return 0;
	}

	la = devm_kzalloc(&hdev->dev, sizeof(*la), GFP_KERNEL);
	if (!la) {
		ret = -ENOMEM;
		goto err_stop;
	}
	la->buf = devm_kzalloc(&hdev->dev, LA_BUF_LEN, GFP_KERNEL);
	if (!la->buf) {
		ret = -ENOMEM;
		goto err_stop;
	}
	la->hdev = hdev;
	la->autonomous = true;
	mutex_init(&la->lock);
#ifdef CONFIG_PM
	INIT_DELAYED_WORK(&la->resume_work, asus_la_resume_work);
#endif
	hid_set_drvdata(hdev, la);

	ret = hid_hw_open(hdev);
	if (ret)
		goto err_stop;
	ret = la_query(la);
	hid_hw_close(hdev);
	if (ret) {
		hid_warn(hdev, "LampArray query failed (%d), acting as plain HID\n",
			 ret);
		hid_set_drvdata(hdev, NULL);
		return 0;
	}

	la->subled[0].color_index = LED_COLOR_ID_RED;
	la->subled[1].color_index = LED_COLOR_ID_GREEN;
	la->subled[2].color_index = LED_COLOR_ID_BLUE;
	la->subled[0].intensity = 255;
	la->subled[1].intensity = 255;
	la->subled[2].intensity = 255;

	la->mc.subled_info = la->subled;
	la->mc.num_colors = ARRAY_SIZE(la->subled);
	la->mc.led_cdev.name = "asus:rgb:kbd_backlight";
	la->mc.led_cdev.max_brightness = 255;
	la->mc.led_cdev.brightness = 255;
	la->mc.led_cdev.brightness_set_blocking = la_brightness_set;
	la->mc.led_cdev.flags = LED_RETAIN_AT_SHUTDOWN;

	ret = led_classdev_multicolor_register(&hdev->dev, &la->mc);
	if (ret) {
		hid_err(hdev, "failed to register LED: %d\n", ret);
		goto err_stop;
	}

	ret = sysfs_create_group(&la->mc.led_cdev.dev->kobj, &la_group);
	if (ret) {
		hid_err(hdev, "failed to create sysfs attributes: %d\n", ret);
		led_classdev_multicolor_unregister(&la->mc);
		goto err_stop;
	}

	return 0;

err_stop:
	hid_set_drvdata(hdev, NULL);
	hid_hw_stop(hdev);
	return ret;
}

static void asus_la_remove(struct hid_device *hdev)
{
	struct asus_la *la = hid_get_drvdata(hdev);

	if (la) {
#ifdef CONFIG_PM
		cancel_delayed_work_sync(&la->resume_work);
#endif
		/* Hand lighting control back to the firmware */
		sysfs_remove_group(&la->mc.led_cdev.dev->kobj, &la_group);
		led_classdev_multicolor_unregister(&la->mc);
		mutex_lock(&la->lock);
		la_set_autonomous(la, true);
		mutex_unlock(&la->lock);
	}
	hid_hw_stop(hdev);
}

#ifdef CONFIG_PM
static void asus_la_resume_work(struct work_struct *work)
{
	struct asus_la *la = container_of(work, struct asus_la,
					  resume_work.work);
	int ret;

	mutex_lock(&la->lock);
	if (!la->autonomous) {
		ret = la_apply_locked(la);
		if (ret)
			hid_warn(la->hdev, "failed to restore colour: %d\n", ret);
	}
	mutex_unlock(&la->lock);
}

static int asus_la_suspend(struct hid_device *hdev, pm_message_t message)
{
	struct asus_la *la = hid_get_drvdata(hdev);

	if (la)
		cancel_delayed_work_sync(&la->resume_work);
	return 0;
}

static int asus_la_reset_resume(struct hid_device *hdev)
{
	struct asus_la *la = hid_get_drvdata(hdev);

	if (la && !la->autonomous) {
		mutex_lock(&la->lock);
		la_apply_locked(la);
		mutex_unlock(&la->lock);
		/*
		 * ITE5570 / EC can take up to ~1 s to settle after s2idle wake
		 * and may reset the LampArray state shortly after resume.
		 */
		schedule_delayed_work(&la->resume_work, msecs_to_jiffies(1000));
	}
	return 0;
}
#endif

static const struct hid_device_id asus_la_devices[] = {
	{ HID_I2C_DEVICE(USB_VENDOR_ID_ASUSTEK, I2C_DEVICE_ID_ASUS_ITE5570) },
	{ }
};
MODULE_DEVICE_TABLE(hid, asus_la_devices);

static struct hid_driver asus_la_driver = {
	.name		= "hid-asus-lamparray",
	.id_table	= asus_la_devices,
	.probe		= asus_la_probe,
	.remove		= asus_la_remove,
#ifdef CONFIG_PM
	.suspend	= asus_la_suspend,
	.resume		= asus_la_reset_resume,
	.reset_resume	= asus_la_reset_resume,
#endif
};
module_hid_driver(asus_la_driver);

MODULE_DESCRIPTION("ASUS Vivobook HID LampArray RGB keyboard backlight");
MODULE_LICENSE("GPL");
